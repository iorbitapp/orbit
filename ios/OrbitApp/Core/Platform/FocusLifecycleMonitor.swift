import Foundation
import Combine
import UIKit
import UserNotifications

/// iOS 没有 UsageStats / Family Controls 授权，无法读取「具体打开了哪个 App」。
/// 因此采用「宽限 + 灵动岛提示」策略：
/// - 进入后台记为「暂离候选」，宽限期内回到 App（典型：回主屏看一眼）撤销，不算退出。
/// - **锁屏 / 息屏不算中断**：数据保护不可用时直接清除离开候选，解锁后也不补报。
/// - **回主屏不算中断**：20 秒宽限内回到 App 一律撤销候选，不生成事件。
/// - 超过宽限期仍在后台 → 视为切到其它 App，生成独立中断事件上报 `events:batch`。
/// - 每次离开生成唯一 `appToken`，避免服务端按 (session, app_token, category, 60s 桶) 去重把
///   同一分钟内的多次切走合并成一次；离开段用队列保存，避免快速多次进出互相覆盖。
/// - 事件 ID / appToken / 时间持久化，后台上报、App 被杀后重启都不重复或丢失。
/// - 结算前必须 `flush(force: true)`，否则服务端结算时读不到事件、不会扣除。
@MainActor
final class FocusLifecycleMonitor: ObservableObject {
    static let shared = FocusLifecycleMonitor()

    /// 当前会话检测到的中断次数，供专注页展示。
    @Published private(set) var interruptionCount = 0
    @Published private(set) var lastInterruptionText: String?

    /// ViewModel 注入：中断发生时弹 Toast。
    var onInterruption: ((String) -> Void)?

    private let api = OrbitAPI.shared
    private let store = OrbitStore.shared
    private let defaults = UserDefaults.standard

    private let pendingKey = "orbit_pending_leave"
    private let countedKey = "orbit_counted_interruption_events"
    private let punishmentKey = "orbit_punishment_enabled"
    private let touchThreshold: TimeInterval = 3
    /// 回主屏宽限：这段时间内回到 App 视为「仅在后台 / 回主屏看一眼」，不计中断。
    /// 默认 10 秒：兼顾「回主屏看一眼」与「切到其它 App 后尽快判定」，可用 DEBUG 环境变量 ORBIT_DEBUG_HOME_GRACE 覆盖。
    private let homeGrace: TimeInterval = {
        #if DEBUG
        if let raw = ProcessInfo.processInfo.environment["ORBIT_DEBUG_HOME_GRACE"],
           let value = Double(raw), value >= 1 { return value }
        #endif
        return 10
    }()
    /// 后台轮询间隔：宽限结束尽快上报，避免长延时。
    private let backgroundReportDelayNanos: UInt64 = 1_000_000_000

    private var cancellables = Set<AnyCancellable>()
    private var leaveLocked = false
    private var backgroundTask: UIBackgroundTaskIdentifier = .invalid
    private var configured = false
    private var isFlushing = false

    private struct PendingLeave: Codable {
        let sessionId: String
        let startAt: Date
        let eventId: String
        /// 每次离开唯一，避免服务端 60 秒桶把多次切走合并成一次。
        var appToken: String

        enum CodingKeys: String, CodingKey { case sessionId, startAt, eventId, appToken }

        init(sessionId: String, startAt: Date, eventId: String, appToken: String) {
            self.sessionId = sessionId
            self.startAt = startAt
            self.eventId = eventId
            self.appToken = appToken
        }

        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            sessionId = try c.decode(String.self, forKey: .sessionId)
            startAt = try c.decode(Date.self, forKey: .startAt)
            eventId = try c.decode(String.self, forKey: .eventId)
            appToken = try c.decodeIfPresent(String.self, forKey: .appToken) ?? "external_app"
        }
    }

    /// 「违规扣除」开关（开启专注页设置）；关闭时只提示中断、不上传事件。
    var punishmentEnabled: Bool {
        get { defaults.object(forKey: punishmentKey) as? Bool ?? true }
        set { defaults.set(newValue, forKey: punishmentKey) }
    }

    // MARK: - 注册生命周期通知

    func configure() {
        guard !configured else { return }
        configured = true
        let nc = NotificationCenter.default

        nc.publisher(for: UIApplication.didEnterBackgroundNotification)
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in Task { @MainActor [weak self] in self?.handleEnterBackground() } }
            .store(in: &cancellables)

        nc.publisher(for: UIApplication.willEnterForegroundNotification)
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in Task { @MainActor [weak self] in self?.handleEnterForeground() } }
            .store(in: &cancellables)

        // 锁屏 / 息屏不算中断：数据保护不可用时清除全部离开候选，解锁后也不补报。
        nc.publisher(for: UIApplication.protectedDataWillBecomeUnavailableNotification)
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in Task { @MainActor [weak self] in
                guard let self else { return }
                self.clearPending()
                self.leaveLocked = true
            } }
            .store(in: &cancellables)

        // 解锁后数据保护恢复：只复位锁屏标记，不补报（候选在锁屏时已清除）。
        nc.publisher(for: UIApplication.protectedDataDidBecomeAvailableNotification)
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in Task { @MainActor [weak self] in self?.handleDataProtectionAvailable() } }
            .store(in: &cancellables)

        // App 被杀后残留的离开段，启动时补报
        Task { @MainActor in await self.flush(force: true) }

        #if DEBUG
        // 自动化验收：ORBIT_DEBUG_SESSION=<sessionId> 指定服务端会话；
        // ORBIT_DEBUG_LEAVE=<秒> 模拟一次指定时长的离开并立即上报。
        if let sid = ProcessInfo.processInfo.environment["ORBIT_DEBUG_SESSION"] {
            // 把其它本地会话收尾，确保 activeSession 取到指定会话
            for var other in store.sessions where other.sessionId != sid && other.isActive {
                other.status = "SETTLED"
                store.saveSession(other)
            }
            if store.sessions.first(where: { $0.sessionId == sid }) == nil {
                store.saveSession(OrbitSession(
                    sessionId: sid,
                    status: "ACTIVE",
                    mode: "light",
                    title: "中断验证",
                    durationSec: 1800,
                    holdAmount: 100,
                    startAt: Date().addingTimeInterval(-60),
                    plannedEndAt: Date().addingTimeInterval(1800),
                    ruleVersion: "rv-default"
                ))
            }
            if ProcessInfo.processInfo.environment["ORBIT_DEBUG_LIVE"] != nil,
               let session = store.sessions.first(where: { $0.sessionId == sid }) {
                FocusLiveActivity.start(session: session)
            }
        }
        if let raw = ProcessInfo.processInfo.environment["ORBIT_DEBUG_LEAVE"],
           let seconds = Double(raw), seconds >= touchThreshold,
           let session = store.activeSession {
            addPending(makePending(sessionId: session.sessionId, startAt: Date().addingTimeInterval(-seconds)))
            Task { @MainActor in await self.flush(force: true) }
        }
        // ORBIT_DEBUG_LEAVE_LOCK=<秒>：模拟「锁屏期间切走 → 解锁后仍在后台」。
        // 期望：锁屏清除候选、解锁不补报，结算 D=0（锁屏不算中断）。
        if let raw = ProcessInfo.processInfo.environment["ORBIT_DEBUG_LEAVE_LOCK"],
           let seconds = Double(raw), seconds >= touchThreshold,
           let session = store.activeSession {
            addPending(makePending(sessionId: session.sessionId, startAt: Date().addingTimeInterval(-seconds)))
            clearPending()          // 锁屏通知：清除候选
            leaveLocked = true
            Task { @MainActor in
                await self.flush(force: true)   // 锁屏态：无候选，不上传
                try? await Task.sleep(nanoseconds: 2_000_000_000)
                self.leaveLocked = false        // 解锁
                await self.flush(force: true)   // 仍无候选，不补报
            }
        }
        #endif
    }

    /// 生成一条离开候选：每次都带唯一 appToken，保证多次切走分别计数。
    private func makePending(sessionId: String, startAt: Date) -> PendingLeave {
        let suffix = UUID().uuidString.replacingOccurrences(of: "-", with: "").prefix(10)
        return PendingLeave(
            sessionId: sessionId,
            startAt: startAt,
            eventId: UUID().uuidString,
            appToken: "external_app_\(suffix)"
        )
    }

    /// 开始新会话：重置本会话中断计数并预请求通知权限。
    func beginSession(sessionId: String) {
        interruptionCount = 0
        lastInterruptionText = nil
        leaveLocked = false
        // 新会话重新计数：清空上一次会话的已计数事件集合。
        defaults.removeObject(forKey: countedKey)
        if let session = store.sessions.first(where: { $0.sessionId == sessionId }) {
            FocusLiveActivity.start(session: session)
        }
        UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound]) { _, _ in }
    }

    /// 会话结束（结算/保护）后调用，清除残留离开段并收起灵动岛。
    func endSession() {
        clearPending()
        FocusLiveActivity.end()
    }

    // MARK: - 前后台处理

    private func handleEnterBackground() {
        #if DEBUG
        NSLog("[Orbit] didEnterBackground active=\(store.activeSession?.sessionId ?? "none")")
        #endif
        guard let session = store.activeSession else { return }
        // 锁屏 / 息屏导致的进入后台不算中断：清除候选、标记锁屏，不启动后台轮询。
        if !UIApplication.shared.isProtectedDataAvailable {
            clearPending()
            leaveLocked = true
            return
        }
        // 每次进入后台都追加一条独立候选，宽限期内回到 App 会撤销；不在这里报中断。
        addPending(makePending(sessionId: session.sessionId, startAt: Date()))
        leaveLocked = false
        FocusLiveActivity.update(phase: "away", interruptions: interruptionCount, session: session)

        // 后台宽限结束后仍不回来，尽快上报；多次重试直到成功或被系统挂起。
        backgroundTask = UIApplication.shared.beginBackgroundTask(withName: "orbit.focus.interrupt") { [weak self] in
            Task { @MainActor [weak self] in self?.endBackgroundTask() }
        }
        Task { @MainActor [weak self] in
            guard let self else { return }
            for _ in 0..<30 {
                try? await Task.sleep(nanoseconds: self.backgroundReportDelayNanos)
                if UIApplication.shared.applicationState != .background { break }
                await self.flush()
                if self.loadPendings().isEmpty { break }
            }
            self.endBackgroundTask()
        }
    }

    /// 回到前台：宽限期内返回视为「只是回到主屏」，撤销候选不算退出；
    /// 若已超过宽限期且候选仍在（例如后台上报失败），则强制补报。
    private func handleEnterForeground() {
        guard let session = store.activeSession else { return }
        // 回到前台时数据保护必然可用，清掉可能残留的锁屏标记。
        leaveLocked = false
        let pendings = loadPendings()
        var hasMature = false
        for p in pendings {
            let age = Date().timeIntervalSince(p.startAt)
            if age >= homeGrace {
                hasMature = true
            } else {
                #if DEBUG
                NSLog("[Orbit] foreground within home grace, cancel pending age=\(age)")
                #endif
                removePending(eventId: p.eventId)
            }
        }
        if hasMature { Task { @MainActor in await self.flush(force: true) } }
        FocusLiveActivity.update(
            phase: "focusing",
            interruptions: interruptionCount,
            session: session
        )
    }

    /// 解锁后数据保护恢复：只复位锁屏标记。锁屏期间的离开候选已在锁屏时清除，不补报。
    private func handleDataProtectionAvailable() {
        leaveLocked = false
    }

    /// 上报全部待处理离开段。锁屏、误触、已关闭违规扣除都会清除该段而不计中断。
    /// `force = true` 用于结算前兜底，跳过「回主屏宽限」。
    func flush(force: Bool = false) async {
        guard !isFlushing else { return }
        isFlushing = true
        defer { isFlushing = false }
        let pendings = loadPendings()
        guard !pendings.isEmpty else { return }
        for pending in pendings {
            await upload(pending, force: force)
        }
    }

    /// 上报单条离开段。
    private func upload(_ pending: PendingLeave, force: Bool) async {
        guard let session = store.sessions.first(where: { $0.sessionId == pending.sessionId }) else {
            removePending(eventId: pending.eventId)
            return
        }
        let age = Date().timeIntervalSince(pending.startAt)
        if !force && age < homeGrace {
            #if DEBUG
            NSLog("[Orbit] flush deferred: home grace age=\(age)")
            #endif
            return
        }
        #if DEBUG
        NSLog("[Orbit] flush start session=\(pending.sessionId) leave=\(pending.startAt) token=\(pending.appToken) protectedAvailable=\(UIApplication.shared.isProtectedDataAvailable) leaveLocked=\(leaveLocked) punish=\(punishmentEnabled)")
        #endif
        if leaveLocked || !UIApplication.shared.isProtectedDataAvailable {
            // 锁屏 / 息屏不算中断：清除该离开段，解锁后也不补报。
            #if DEBUG
            NSLog("[Orbit] flush skipped: lock screen, drop pending (not an interruption)")
            #endif
            removePending(eventId: pending.eventId)
            return
        }
        // 事件时间必须落在服务端 grace 窗口内，不能超过计划结束时间
        let end = min(Date(), session.plannedEndAt.addingTimeInterval(60))
        let duration = end.timeIntervalSince(pending.startAt)
        if duration < touchThreshold {
            // 后台任务可能被系统提前唤醒；仍在后台时保留该段，等稍后或回前台再上报。
            // 已回到前台则视为误触，直接丢弃。
            if UIApplication.shared.applicationState != .background { removePending(eventId: pending.eventId) }
            #if DEBUG
            NSLog("[Orbit] flush below touch threshold duration=\(duration) state=\(UIApplication.shared.applicationState.rawValue)")
            #endif
            return
        }

        // 判定为中断：计数 / 提醒 / 灵动岛前移到判定瞬间，不依赖网络上报是否成功。
        // 用持久化的 eventId 集合去重：同一段离开即使后台重试、服务端返回 duplicates，
        // 也只计一次、只提醒一次，避免「次数不对」。
        let seconds = Int(duration)
        if !isCounted(pending.eventId) {
            markCounted(pending.eventId)
            interruptionCount += 1
            let text = punishmentEnabled
                ? "检测到离开 App \(seconds) 秒，已记为中断，结算时按规则扣除"
                : "检测到离开 App \(seconds) 秒（违规扣除已关闭，仅提示）"
            lastInterruptionText = text
            onInterruption?(text)
            postInterruptionNotification()
            FocusLiveActivity.update(
                phase: "interrupted",
                interruptions: interruptionCount,
                session: session
            )
            #if DEBUG
            NSLog("[Orbit] interruption counted locally count=\(interruptionCount) seconds=\(seconds)")
            #endif
        }

        // 违规扣除关闭：本地已提醒，不上报、不记账，直接清除该段。
        guard punishmentEnabled else {
            removePending(eventId: pending.eventId)
            endBackgroundTask()
            return
        }

        // 网络上报只负责服务端记账：成功即清除该段；失败保留 pending 供下次补报，
        // 但计数/提醒已由上面的去重集合保证不会重复。
        let event = EventUploadDto(
            eventId: pending.eventId,
            category: "short_video",
            appToken: pending.appToken,
            startAt: iso(pending.startAt),
            endAt: iso(end),
            source: "app_lifecycle",
            quality: "normal",
            confidence: 0.9
        )
        do {
            #if DEBUG
            NSLog("[Orbit] flush upload start=\(event.startAt) end=\(event.endAt)")
            #endif
            let response = try await api.uploadEvents(
                sessionId: pending.sessionId,
                body: EventBatchRequest(batchId: UUID().uuidString, events: [event])
            )
            #if DEBUG
            NSLog("[Orbit] flush uploaded accepted=\(response.accepted) duplicates=\(response.duplicates)")
            #endif
            removePending(eventId: pending.eventId)
            endBackgroundTask()
        } catch {
            #if DEBUG
            NSLog("[Orbit] flush failed: \(error)")
            #endif
            // 会话已结束无法再收事件；其余错误保留 pending，下次启动/结算再补报
            if case APIError.server(let code, _, _, _) = error, code == "CONFLICT" {
                removePending(eventId: pending.eventId)
            }
        }
    }

    // MARK: - 通知与后台任务

    private func postInterruptionNotification() {
        let content = UNMutableNotificationContent()
        content.title = "专注已中断"
        content.body = "检测到离开 Orbit，本次离开将按规则记录，结算时扣除光子。"
        content.sound = .default
        let request = UNNotificationRequest(
            identifier: "orbit-interrupt-\(UUID().uuidString)",
            content: content,
            trigger: UNTimeIntervalNotificationTrigger(timeInterval: 1, repeats: false)
        )
        UNUserNotificationCenter.current().add(request)
    }

    private func endBackgroundTask() {
        guard backgroundTask != .invalid else { return }
        UIApplication.shared.endBackgroundTask(backgroundTask)
        backgroundTask = .invalid
    }

    // MARK: - 持久化与格式化

    /// 兼容旧版单条存储：优先按数组解，失败再按单条解。
    private func loadPendings() -> [PendingLeave] {
        guard let data = defaults.data(forKey: pendingKey) else { return [] }
        if let arr = try? JSONDecoder().decode([PendingLeave].self, from: data) { return arr }
        if let single = try? JSONDecoder().decode(PendingLeave.self, from: data) { return [single] }
        return []
    }

    private func savePendings(_ items: [PendingLeave]) {
        if let data = try? JSONEncoder().encode(items) {
            defaults.set(data, forKey: pendingKey)
        }
    }

    private func addPending(_ pending: PendingLeave) {
        var items = loadPendings()
        // 只保留当前会话的候选，跨会话残留直接丢弃
        items.removeAll { $0.sessionId != pending.sessionId }
        items.append(pending)
        savePendings(items)
    }

    private func removePending(eventId: String) {
        var items = loadPendings()
        items.removeAll { $0.eventId == eventId }
        savePendings(items)
        if items.isEmpty { leaveLocked = false }
    }

    private func clearPending() {
        defaults.removeObject(forKey: pendingKey)
        leaveLocked = false
    }

    // MARK: - 已计数事件去重

    private func countedEvents() -> Set<String> {
        guard let arr = defaults.stringArray(forKey: countedKey) else { return [] }
        return Set(arr)
    }

    private func isCounted(_ eventId: String) -> Bool {
        countedEvents().contains(eventId)
    }

    private func markCounted(_ eventId: String) {
        var set = countedEvents()
        set.insert(eventId)
        defaults.set(Array(set), forKey: countedKey)
    }

    private func iso(_ date: Date) -> String {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return formatter.string(from: date)
    }
}
