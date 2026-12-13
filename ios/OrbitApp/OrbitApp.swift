import SwiftUI

@main
struct OrbitApp: App {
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

    /// 每个分区独立导航栈：TabView 作为根容器时，下钻页面不会覆盖底栏。
    @State private var homePath: [Route] = []
    @State private var recordsPath: [Route] = []
    @State private var photonPath: [Route] = []
    @State private var profilePath: [Route] = []

    enum Route: Hashable {
        case setup, focus, recharge, account, subscription, result(SessionResultDto)

        // SessionResultDto 含非 Hashable 关联值，按 case 身份比较即可满足导航栈需求
        static func == (lhs: Route, rhs: Route) -> Bool {
            switch (lhs, rhs) {
            case (.setup, .setup), (.focus, .focus), (.recharge, .recharge),
                 (.account, .account), (.subscription, .subscription), (.result, .result):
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
                } else if let error = vm.errorMessage {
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

    // MARK: - 原生液态玻璃底栏

    /// iOS 27 官方实现：TabView 自身绘制 Liquid Glass 底栏与左右切换时的系统形变。
    /// 不添加任何自定义背景/material/blur，避免遮盖系统玻璃。
    @ViewBuilder
    private var mainTabView: some View {
        let tabs = TabView(selection: $tab) {
            tabNavigation(path: $homePath) {
                HomeScreen(
                    vm: vm,
                    onStartFocus: { homePath.append(.setup) },
                    onOpenFocus: { homePath.append(.focus) },
                    onViewRecords: { tab = "records" }
                )
            }
            .modifier(TabSwipeModifier(selection: $tab, order: Self.tabOrder))
            .tabItem { OrbitTabLabel(tab: .home) }
            .tag("home")

            tabNavigation(path: $recordsPath) {
                RecordsScreen(vm: vm)
            }
            .modifier(TabSwipeModifier(selection: $tab, order: Self.tabOrder))
            .tabItem { OrbitTabLabel(tab: .records) }
            .tag("records")

            tabNavigation(path: $photonPath) {
                PhotonScreen(vm: vm) { photonPath.append(.recharge) }
            }
            .modifier(TabSwipeModifier(selection: $tab, order: Self.tabOrder))
            .tabItem { OrbitTabLabel(tab: .photon) }
            .tag("photon")

            tabNavigation(path: $profilePath) {
                SettingsScreen(
                    vm: vm,
                    onAccount: { profilePath.append(.account) },
                    onSubscription: { profilePath.append(.subscription) },
                    onDeleteAccount: nil
                )
            }
            .modifier(TabSwipeModifier(selection: $tab, order: Self.tabOrder))
            .tabItem { OrbitTabLabel(tab: .profile) }
            .tag("profile")
        }
        .tint(OrbitTheme.accent)

        if #available(iOS 26.0, *) {
            tabs.tabBarMinimizeBehavior(.onScrollDown)
        } else {
            tabs
        }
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
        }
    }
}

/// 左右滑动切换 Tab。玻璃与切换形变仍由系统 TabView 绘制，
/// 这里只负责把水平手势翻译成 selection 变化；忽略左边缘以保护系统返回手势。
private struct TabSwipeModifier: ViewModifier {
    @Binding var selection: String
    let order: [String]

    func body(content: Content) -> some View {
        content.simultaneousGesture(
            DragGesture(minimumDistance: 60)
                .onEnded { value in
                    guard value.startLocation.x > 32 else { return }
                    let dx = value.translation.width
                    let dy = value.translation.height
                    guard abs(dx) > 80, abs(dx) > abs(dy) * 1.5 else { return }
                    guard let index = order.firstIndex(of: selection) else { return }
                    let next = index + (dx < 0 ? 1 : -1)
                    guard order.indices.contains(next) else { return }
                    selection = order[next]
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
