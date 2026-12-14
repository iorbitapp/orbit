import Foundation
import Combine
import UIKit
import UserNotifications

/// iOS 没有 UsageStats / Family Controls 授权，无法读取「具体打开了哪个 App」。
/// 因此采用「宽限期 + 灵动岛提示」策略：
/// - 进入后台先记为「暂离候选」，不立刻上报；灵动岛显示「暂离宽限中」。
/// - 在 `homeGrace` 内回到 App（典型场景：只是回主屏看一眼、没有其它操作）→ 撤销候选，**不算退出**。
/// - 超过宽限期仍在后台 → 视为切到了其它 App，生成中断事件上报 `events:batch`。
/// - 锁屏 / 息屏不中断：protectedData 不可用即视为锁屏；离开不足 3 秒也不生成事件。
/// - 事件 ID 与离开段持久化到 UserDefaults，后台上报 / App 被杀后重启都不重复或丢失。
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
    private let punishmentKey = "orbit_punishment_enabled"
    private let touchThreshold: TimeInterval = 3
    /// 回主屏宽限：这段时间内回到 App 视为「仅在后台」，不计中断。
    private let homeGrace: TimeInterval = {
        #if DEBUG
        if let raw = ProcessInfo.processInfo.environment["ORBIT_DEBUG_HOME_GRACE"],
           let value = Double(raw), value >= 1 { return value }
        #endif
        return 20
    }()
    private let backgroundReportDelayNanos: UInt64 = 5_000_000_000

    private var cancellables = Set<AnyCancellable>()
    private var leaveLocked = false
    private var backgroundTask: UIBackgroundTaskIdentifier = .invalid
    private var configured = false
    private var isFlushing = false

    private struct PendingLeave: Codable {
        let sessionId: String
        let startAt: Date
        let eventId: String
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

        // 锁屏后系统数据保护变为不可用，据此排除「息屏/锁屏」
        nc.publisher(for: UIApplication.protectedDataWillBecomeUnavailableNotification)
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in Task { @MainActor [weak self] in
                guard let self, self.loadPending() != nil else { return }
                self.leaveLocked = true
            } }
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
            save(PendingLeave(
                sessionId: session.sessionId,
                startAt: Date().addingTimeInterval(-seconds),
                eventId: UUID().uuidString
            ))
            Task { @MainActor in await self.flush(force: true) }
        }
        #endif
    }

    /// 开始新会话：重置本会话中断计数并预请求通知权限。
    func beginSession(sessionId: String) {
        interruptionCount = 0
        lastInterruptionText = nil
        leaveLocked = false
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
        // 只记录「暂离候选」，宽限期内回到 App 会撤销；不在这里报中断。
        save(PendingLeave(
            sessionId: session.sessionId,
            startAt: Date(),
            eventId: UUID().uuidString
        ))
        leaveLocked = !UIApplication.shared.isProtectedDataAvailable
        FocusLiveActivity.update(phase: "away", interruptions: interruptionCount, session: session)

        // 后台宽限结束后仍不回来，才尝试上报；多次重试直到成功或被系统挂起。
        backgroundTask = UIApplication.shared.beginBackgroundTask(withName: "orbit.focus.interrupt") { [weak self] in
            Task { @MainActor [weak self] in self?.endBackgroundTask() }
        }
        Task { @MainActor [weak self] in
            guard let self else { return }
            for _ in 0..<8 {
                try? await Task.sleep(nanoseconds: self.backgroundReportDelayNanos)
                if UIApplication.shared.applicationState != .background { break }
                await self.flush()
                if self.loadPending() == nil { break }
            }
            self.endBackgroundTask()
        }
    }

    /// 回到前台：宽限期内返回视为「只是回到主屏」，撤销候选不算退出；
    /// 若已超过宽限期且候选仍在（例如后台上报失败），则强制补报。
    private func handleEnterForeground() {
        guard let session = store.activeSession else { return }
        if let pending = loadPending() {
            let age = Date().timeIntervalSince(pending.startAt)
            if age >= homeGrace {
                Task { @MainActor in await self.flush(force: true) }
            } else {
                #if DEBUG
                NSLog("[Orbit] foreground within home grace, cancel pending age=\(age)")
                #endif
                clearPending()
            }
        }
        FocusLiveActivity.update(
            phase: "focusing",
            interruptions: interruptionCount,
            session: session
        )
    }

    /// 上报待处理离开段。锁屏、误触、已关闭违规扣除都会清除该段。
    /// `force = true` 用于结算前兜底，跳过「回主屏宽限」。
    func flush(force: Bool = false) async {
        guard !isFlushing else { return }
        isFlushing = true
        defer { isFlushing = false }
        guard let pending = loadPending() else { return }
        guard let session = store.sessions.first(where: { $0.sessionId == pending.sessionId }) else {
            clearPending()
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
        NSLog("[Orbit] flush start session=\(pending.sessionId) leave=\(pending.startAt) protectedAvailable=\(UIApplication.shared.isProtectedDataAvailable) leaveLocked=\(leaveLocked) punish=\(punishmentEnabled)")
        #endif
        if leaveLocked || !UIApplication.shared.isProtectedDataAvailable {
            #if DEBUG
            NSLog("[Orbit] flush skipped: lock screen")
            #endif
            clearPending()
            return
        }
        // 事件时间必须落在服务端 grace 窗口内，不能超过计划结束时间
        let end = min(Date(), session.plannedEndAt.addingTimeInterval(60))
        let duration = end.timeIntervalSince(pending.startAt)
        if duration < touchThreshold {
            // 后台任务可能被系统提前唤醒；仍在后台时保留该段，等稍后或回前台再上报。
            // 已回到前台则视为误触，直接丢弃。
            if UIApplication.shared.applicationState != .background { clearPending() }
            #if DEBUG
            NSLog("[Orbit] flush below touch threshold duration=\(duration) state=\(UIApplication.shared.applicationState.rawValue)")
            #endif
            return
        }

        let seconds = Int(duration)
        guard punishmentEnabled else {
            clearPending()
            lastInterruptionText = "检测到离开 App \(seconds) 秒（违规扣除已关闭，仅提示）"
            onInterruption?(lastInterruptionText ?? "")
            return
        }

        let event = EventUploadDto(
            eventId: pending.eventId,
            category: "short_video",
            appToken: "external_app",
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
            clearPending()
            endBackgroundTask()
            guard response.accepted > 0 || response.duplicates > 0 else { return }
            interruptionCount += 1
            let text = "检测到离开 App \(seconds) 秒，已记为中断，结算时按规则扣除"
            lastInterruptionText = text
            onInterruption?(text)
            postInterruptionNotification()
            FocusLiveActivity.update(
                phase: "interrupted",
                interruptions: interruptionCount,
                session: session
            )
        } catch {
            #if DEBUG
            NSLog("[Orbit] flush failed: \(error)")
            #endif
            // 会话已结束无法再收事件；其余错误保留 pending，下次启动/结算再补报
            if case APIError.server(let code, _, _, _) = error, code == "CONFLICT" {
                clearPending()
            }
        }
    }

    // MARK: - 通知与后台任务

    private func postInterruptionNotification() {
        let content = UNMutableNotificationContent()
        content.title = "专注已中断"
        content.body = "检测到离开知止 Orbit，本次离开将按规则记录，结算时扣除光子。"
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

    private func loadPending() -> PendingLeave? {
        guard let data = defaults.data(forKey: pendingKey) else { return nil }
        return try? JSONDecoder().decode(PendingLeave.self, from: data)
    }

    private func save(_ pending: PendingLeave) {
        if let data = try? JSONEncoder().encode(pending) {
            defaults.set(data, forKey: pendingKey)
        }
    }

    private func clearPending() {
        defaults.removeObject(forKey: pendingKey)
        leaveLocked = false
    }

    private func iso(_ date: Date) -> String {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return formatter.string(from: date)
    }
}
