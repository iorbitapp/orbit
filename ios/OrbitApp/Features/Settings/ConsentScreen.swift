import SwiftUI

/// 隐私同意页（对齐 Android 启动时的隐私确认）
struct ConsentScreen: View {
    @ObservedObject var vm: OrbitViewModel
    @State private var agreed = false
    @State private var adult = false

    var body: some View {
        OrbitBackground {
            ScrollView {
                VStack(spacing: 20) {
                    Spacer(minLength: 30)
                    Text("知止 Orbit")
                        .font(.largeTitle)
                        .fontWeight(.light)
                        .foregroundColor(OrbitTheme.ink)
                    Text("懂停止，才走得远").foregroundColor(OrbitTheme.subInk)

                    GlassCard {
                        Text("使用前，请确认你的数据边界")
                            .font(.headline)
                            .foregroundColor(OrbitTheme.ink)
                        Text("专注功能会在你授权后记录计时与任务数据，iOS 版不会读取你其他应用的使用记录、消息或内容。手机号绑定与实名认证是独立可选功能，需分别授权。")
                            .foregroundColor(OrbitTheme.subInk)
                            .font(.subheadline)
                    }

                    VStack(alignment: .leading, spacing: 12) {
                        Toggle(isOn: $agreed) {
                            Text("我已阅读并同意《隐私政策》（consent-v1），了解账户、任务与事件数据的用途")
                                .font(.footnote)
                                .foregroundColor(OrbitTheme.ink)
                        }
                        Toggle(isOn: $adult) {
                            Text("我确认已年满 18 周岁；实名结果为未成年人时将停止惩罚性任务")
                                .font(.footnote)
                                .foregroundColor(OrbitTheme.ink)
                        }
                        .toggleStyle(SwitchToggleStyle(tint: OrbitTheme.indigo))
                    }
                    .padding(.horizontal, 4)

                    PrimaryButton(text: vm.busy ? "创建中…" : "同意并开始", enabled: agreed && adult && !vm.busy) {
                        Task { await vm.createAnonymousAccount() }
                    }
                    Spacer(minLength: 30)
                }
                .padding(24)
            }
        }
    }
}
