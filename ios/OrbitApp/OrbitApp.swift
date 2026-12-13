import SwiftUI

@main
struct OrbitApp: App {
    @StateObject private var vm = OrbitViewModel()
    @State private var tab = "home"
    @State private var path: [Route] = []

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
                    mainContent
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
            // 全局锁定浅色：背景是固定浅色渐变，深色模式下未显式设色的文字会变白导致白底白字
            .preferredColorScheme(.light)
        }
    }

    @ViewBuilder
    private var mainContent: some View {
        NavigationStack(path: $path) {
            ZStack(alignment: .bottom) {
                Group {
                    switch tab {
                    case "records":
                        RecordsScreen(vm: vm)
                    case "photon":
                        PhotonScreen(vm: vm) { path.append(.recharge) }
                    case "profile":
                        SettingsScreen(
                            vm: vm,
                            onAccount: { path.append(.account) },
                            onSubscription: { path.append(.subscription) },
                            onDeleteAccount: nil
                        )
                    default:
                        HomeScreen(
                            vm: vm,
                            onStartFocus: { path.append(.setup) },
                            onOpenFocus: { path.append(.focus) },
                            onViewRecords: { tab = "records" }
                        )
                    }
                }
                .padding(.bottom, 72)

                LiquidGlassTabBar(selected: tab, tabs: LiquidGlassTab.defaultTabs) { route in
                    tab = route
                }
            }
            .ignoresSafeArea(.keyboard, edges: .bottom)
            .navigationDestination(for: Route.self) { route in
                switch route {
                case .setup:
                    SetupScreen(vm: vm, onStart: {
                        path = [.focus]
                    }, onBack: { path.removeLast() })
                case .focus:
                    if let session = vm.activeSession {
                        FocusScreen(vm: vm, session: session) {
                            path = []
                            Task { await vm.refreshAccount() }
                        }
                    } else {
                        VStack {
                            Text("当前没有进行中的任务")
                            PrimaryButton(text: "返回") { path = [] }
                        }
                    }
                case .recharge:
                    RechargeScreen(vm: vm, onBack: { path.removeLast() })
                case .account:
                    AccountScreen(vm: vm, onBack: { path.removeLast() })
                case .subscription:
                    SubscriptionScreen(vm: vm, onBack: { path.removeLast() })
                case .result(let result):
                    ResultScreen(result: result) { path = [] }
                }
            }
        }
    }
}

private struct ToastView: View {
    let text: String
    let color: Color
    var body: some View {
        Text(text)
            .font(.subheadline)
            .foregroundColor(.white)
            .padding(.horizontal, 16)
            .padding(.vertical, 10)
            .background(color.opacity(0.92))
            .cornerRadius(20)
            .padding(.top, 44)
            .shadow(radius: 8)
    }
}
