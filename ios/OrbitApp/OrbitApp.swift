import SwiftUI
import UIKit

@main
struct OrbitApp: App {
    init() {
        // 使用自绘悬浮胶囊底栏，强制隐藏 UIKit 原生 tabBar（包括 iOS 26+ 的玻璃背景）。
        UITabBar.appearance().isHidden = true
    }

    @StateObject private var vm = OrbitViewModel()

    /// 原生 TabView 的选中项。用 String 复用现有路由标识，避免改动各页面回调。
    /// DEBUG 下可用 SIMCTL_CHILD_ORBIT_DEBUG_TAB 预选 tab，方便自动化截图验证。
    @State private var tab: String = {
        #if DEBUG
        ProcessInfo.processInfo.environment["ORBIT_DEBUG_TAB"] ?? "home"
        #else
        "home"
        #endif
    }()
    private static let tabOrder = ["home", "records", "photon", "profile"]

    /// 只在当前分区根页面响应左右滑动，避免在详情/form 页误切 Tab，
    /// 同时保留系统左边缘的返回手势。
    private var selectedPathIsRoot: Bool {
        switch tab {
        case "home": return homePath.isEmpty
        case "records": return recordsPath.isEmpty
        case "photon": return photonPath.isEmpty
        case "profile": return profilePath.isEmpty
        default: return false
        }
    }

    /// 每个分区独立导航栈：TabView 作为根容器时，下钻页面不会覆盖底栏。
    /// DEBUG 下可用 ORBIT_DEBUG_ROUTE=setup 直接打开开启专注页，便于验证计费文案。
    @State private var homePath: [Route] = {
        #if DEBUG
        let route = ProcessInfo.processInfo.environment["ORBIT_DEBUG_ROUTE"]
        if route == "setup" { return [.setup] }
        if route == "relax" { return [.relax] }
        #endif
        return []
    }()
    @State private var recordsPath: [Route] = []
    @State private var photonPath: [Route] = []
    @State private var profilePath: [Route] = []

    enum Route: Hashable {
        case setup, focus, recharge, account, subscription, result(SessionResultDto), relax

        // SessionResultDto 含非 Hashable 关联值，按 case 身份比较即可满足导航栈需求
        static func == (lhs: Route, rhs: Route) -> Bool {
            switch (lhs, rhs) {
            case (.setup, .setup), (.focus, .focus), (.recharge, .recharge),
                 (.account, .account), (.subscription, .subscription), (.result, .result),
                 (.relax, .relax):
                return true
            default:
                return false
            }
        }

        func hash(into hasher: inout Hasher) {
            switch self {
            case .setup: hasher.combine(0)
            case .focus: hasher.combine(1)
            case .recharge: hasher.combine(2)
            case .account: hasher.combine(3)
            case .subscription: hasher.combine(4)
            case .result: hasher.combine(5)
            case .relax: hasher.combine(6)
            }
        }
    }

    var body: some Scene {
        WindowGroup {
            ZStack {
                if !vm.ready {
                    ProgressView("连接中…")
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .background(OrbitTheme.mist.ignoresSafeArea())
                } else if vm.needsConsent {
                    ConsentScreen(vm: vm)
                } else {
                    mainTabView
                }
            }
            .overlay(alignment: .top) {
                if let notice = vm.notice {
                    ToastView(text: notice, color: OrbitTheme.mint)
                        .onAppear {
                            DispatchQueue.main.asyncAfter(deadline: .now() + 2.5) { vm.dismissNotice() }
                        }
                } else if let error = vm.errorMessage, !vm.needsConsent {
                    // 同意页（尚未授权）不弹网络错误，避免引导阶段误导用户。
                    ToastView(text: error, color: OrbitTheme.error)
                        .onAppear {
                            DispatchQueue.main.asyncAfter(deadline: .now() + 4) { vm.dismissError() }
                        }
                }
            }
            .animation(.easeInOut(duration: 0.2), value: vm.notice)
            // 跟随系统浅色/深色外观；Liquid Glass 由 iOS 26+ 原生 TabView 提供
        }
    }

    // MARK: - 半透明悬浮底栏（支付宝风格 + 官方 Liquid Glass）

    /// TabView 只负责页面管理与 selection；底栏用官方 glassEffect 自绘，
    /// 因此既能得到支付宝式半透明胶囊，又保留 iOS 26+ 原生玻璃材质与选中形变。
    @ViewBuilder
    private var mainTabView: some View {
        let tabs = TabView(selection: $tab) {
            tabNavigation(path: $homePath) {
                HomeScreen(
                    vm: vm,
                    onStartFocus: { homePath.append(.setup) },
                    onOpenFocus: { homePath.append(.focus) },
                    onViewRecords: { tab = "records" },
                    onOpenRelax: { homePath.append(.relax) }
                )
            }
            .tag("home")

            tabNavigation(path: $recordsPath) {
                RecordsScreen(vm: vm)
            }
            .tag("records")

            tabNavigation(path: $photonPath) {
                PhotonScreen(vm: vm) { photonPath.append(.recharge) }
            }
            .tag("photon")

            tabNavigation(path: $profilePath) {
                SettingsScreen(
                    vm: vm,
                    onAccount: { profilePath.append(.account) },
                    onSubscription: { profilePath.append(.subscription) },
                    onDeleteAccount: nil
                )
            }
            .tag("profile")
        }
        .toolbar(.hidden, for: .tabBar)

        ZStack(alignment: .bottom) {
            // TabView 留出底栏高度，内容不会被悬浮胶囊遮挡；胶囊本身贴底显示。
            tabs.padding(.bottom, 84)
            OrbitGlassTabBar(selection: $tab, tabs: LiquidGlassTab.defaultTabs)
        }
        .modifier(
            TabSwipeModifier(
                selection: $tab,
                order: Self.tabOrder,
                enabled: selectedPathIsRoot
            )
        )
        .sensoryFeedback(.selection, trigger: tab)
    }

    /// 每个 tab 内部独立 NavigationStack，下钻时底栏保持可见。
    @ViewBuilder
    private func tabNavigation<Content: View>(
        path: Binding<[Route]>,
        @ViewBuilder content: () -> Content
    ) -> some View {
        NavigationStack(path: path) {
            content()
                .navigationDestination(for: Route.self) { route in
                    destination(for: route, path: path)
                }
        }
    }

    @ViewBuilder
    private func destination(for route: Route, path: Binding<[Route]>) -> some View {
        switch route {
        case .setup:
            SetupScreen(vm: vm, onStart: {
                path.wrappedValue = [.focus]
            }, onBack: {
                path.wrappedValue.removeLast()
            }, onRecharge: {
                path.wrappedValue.append(.recharge)
            })
        case .focus:
            if let session = vm.activeSession {
                FocusScreen(vm: vm, session: session) {
                    path.wrappedValue = []
                    Task { await vm.refreshAccount() }
                }
            } else {
                VStack {
                    Text("当前没有进行中的任务")
                    PrimaryButton(text: "返回") { path.wrappedValue = [] }
                }
            }
        case .recharge:
            RechargeScreen(vm: vm, onBack: { path.wrappedValue.removeLast() })
        case .account:
            AccountScreen(vm: vm, onBack: { path.wrappedValue.removeLast() })
        case .subscription:
            SubscriptionScreen(vm: vm, onBack: { path.wrappedValue.removeLast() })
        case .result(let result):
            ResultScreen(result: result) { path.wrappedValue = [] }
        case .relax:
            RelaxScreen { path.wrappedValue.removeLast() }
        }
    }
}

/// 左右滑动切换 Tab。手势挂在整屏容器上，因此悬浮底栏区域也能响应；
/// 只改 selection，玻璃形变仍由官方 glassEffect / TabView 绘制。
private struct TabSwipeModifier: ViewModifier {
    @Binding var selection: String
    let order: [String]
    let enabled: Bool

    func body(content: Content) -> some View {
        content.simultaneousGesture(
            DragGesture(minimumDistance: 40)
                .onEnded { value in
                    guard enabled else { return }
                    // 底栏自带按住拖拽切换，整屏手势排除底部区域，避免一次拖拽切两次
                    guard value.startLocation.y < UIScreen.main.bounds.height - 110 else { return }
                    // 保护系统左边缘返回手势
                    guard value.startLocation.x > 28 else { return }
                    let dx = value.translation.width
                    let dy = value.translation.height
                    guard abs(dx) > 60, abs(dx) > abs(dy) * 1.8 else { return }
                    guard let index = order.firstIndex(of: selection) else { return }
                    let next = index + (dx < 0 ? 1 : -1)
                    guard order.indices.contains(next) else { return }
                    withAnimation(.smooth(duration: 0.28)) {
                        selection = order[next]
                    }
                }
        )
    }
}

private struct ToastView: View {
    let text: String
    let color: Color
    var body: some View {
        Text(text)
            .font(.subheadline)
            .foregroundStyle(OrbitTheme.toastText)
            .padding(.horizontal, 16)
            .padding(.vertical, 10)
            .background(color.opacity(0.92))
            .cornerRadius(20)
            .padding(.top, 44)
            .shadow(radius: 8)
    }
}
