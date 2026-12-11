import SwiftUI

@main
struct OrbitApp: App {
    @StateObject private var vm = OrbitViewModel()
    @State private var tab = "home"
    @State private var path: [Route] = []

    enum Route: Hashable {
        case setup, focus, recharge, account, subscription, result(SessionResultDto)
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

                LiquidGlassTabBar(selected: tab, tabs: .defaultTabs) { route in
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
