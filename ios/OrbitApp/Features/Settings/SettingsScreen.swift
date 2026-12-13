import SwiftUI
import Foundation

/// 「我的」页：账户信息、安全与偏好入口。
struct SettingsScreen: View {
    @ObservedObject var vm: OrbitViewModel

    let onAccount: () -> Void
    let onSubscription: () -> Void
    let onDeleteAccount: (() -> Void)?

    @State private var showClearConfirm = false
    @State private var showDeleteConfirm = false

    init(
        vm: OrbitViewModel,
        onAccount: @escaping () -> Void,
        onSubscription: @escaping () -> Void,
        onDeleteAccount: (() -> Void)? = nil
    ) {
        self.vm = vm
        self.onAccount = onAccount
        self.onSubscription = onSubscription
        self.onDeleteAccount = onDeleteAccount
    }

    // MARK: - 派生数据

    private var phoneText: String {
        if let mask = vm.profile?.phoneMask, !mask.isEmpty { return mask }
        return "未绑定手机号"
    }

    private var realNameText: String {
        guard let status = vm.profile?.realName.status else { return "未实名" }
        switch status {
        case "verified": return "已实名"
        case "unverified": return "未实名"
        case "pending", "reviewing": return "审核中"
        case "failed", "rejected": return "认证未通过"
        default: return status
        }
    }

    private var minorText: String {
        vm.profile?.isMinor == true ? "是" : "否"
    }

    private var planText: String {
        vm.subscription?.plan ?? "free"
    }

    // MARK: - 页面

    var body: some View {
        OrbitBackground {
            ScrollView {
                VStack(spacing: 0) {
                    ScreenHeader(title: "我的", subtitle: "管理你的账户与偏好")

                    VStack(alignment: .leading, spacing: 16) {
                        accountCard
                        listCard
                        dangerCard
                        footerText
                    }
                    .padding(.horizontal, 20)
                    .padding(.top, 4)
                    .padding(.bottom, 28)
                }
            }
        }
        .task { await vm.refresh() }
        .alert("清除数据", isPresented: $showClearConfirm) {
            Button("取消", role: .cancel) {}
            Button("清除", role: .destructive) {
                vm.store.clearAll()
            }
        } message: {
            Text("将清除本机的登录凭证、专注会话与应用规则，且不可恢复。")
        }
        .alert("注销账号", isPresented: $showDeleteConfirm) {
            Button("取消", role: .cancel) {}
            Button("继续", role: .destructive) {
                onDeleteAccount?()
            }
        } message: {
            Text("注销后账户内光子与记录将无法找回，请确认继续。")
        }
    }

    // MARK: - 账户卡片

    private var accountCard: some View {
        GlassCard(padding: 18) {
            VStack(alignment: .leading, spacing: 14) {
                HStack(spacing: 12) {
                    ZStack {
                        Circle()
                            .fill(OrbitTheme.indigo.opacity(0.14))
                        Image(systemName: "person.fill")
                            .font(.system(size: 22, weight: .semibold))
                            .foregroundStyle(OrbitTheme.accent)
                    }
                    .frame(width: 54, height: 54)

                    VStack(alignment: .leading, spacing: 4) {
                        Text(phoneText)
                            .font(.system(size: 16, weight: .semibold))
                            .foregroundStyle(OrbitTheme.ink)
                        Text(vm.profile?.accountType == "anon" ? "匿名账户" : "已登录账户")
                            .font(.system(size: 12))
                            .foregroundStyle(OrbitTheme.subInk)
                    }
                    Spacer(minLength: 4)
                }

                HStack(spacing: 0) {
                    infoColumn(title: "实名状态", value: realNameText, color: OrbitTheme.accent)
                    Rectangle().fill(OrbitTheme.outline).frame(width: 1, height: 32)
                    infoColumn(title: "是否未成年", value: minorText, color: OrbitTheme.amberText)
                    Rectangle().fill(OrbitTheme.outline).frame(width: 1, height: 32)
                    infoColumn(title: "当前套餐", value: planText, color: OrbitTheme.mintText)
                }
            }
        }
    }

    private func infoColumn(title: String, value: String, color: Color) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title)
                .font(.system(size: 11))
                .foregroundStyle(OrbitTheme.subInk)
            Text(value)
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(color)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 4)
    }

    // MARK: - 功能列表

    private var listCard: some View {
        GlassCard(padding: 8) {
            VStack(spacing: 0) {
                settingsRow(
                    icon: "lock.shield",
                    title: "账号与安全",
                    detail: vm.profile?.phoneMask == nil ? "绑定手机号，保护你的光子记录" : phoneText
                ) {
                    onAccount()
                }

                Divider().background(OrbitTheme.outline)

                settingsRow(
                    icon: "crown",
                    title: "会员订阅",
                    detail: "当前套餐：\(planText)"
                ) {
                    onSubscription()
                }

                Divider().background(OrbitTheme.outline)

                aboutRow
            }
        }
    }

    private func settingsRow(
        icon: String,
        title: String,
        detail: String?,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            HStack(spacing: 12) {
                Image(systemName: icon)
                    .font(.system(size: 17, weight: .semibold))
                    .foregroundStyle(OrbitTheme.accent)
                    .frame(width: 26)
                VStack(alignment: .leading, spacing: 3) {
                    Text(title)
                        .font(.system(size: 14, weight: .medium))
                        .foregroundStyle(OrbitTheme.ink)
                    if let detail, !detail.isEmpty {
                        Text(detail)
                            .font(.system(size: 11))
                            .foregroundStyle(OrbitTheme.subInk)
                            .lineLimit(1)
                    }
                }
                Spacer(minLength: 4)
                Image(systemName: "chevron.right")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(OrbitTheme.subInk)
            }
            .padding(.vertical, 12)
            .padding(.horizontal, 10)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private var aboutRow: some View {
        HStack(spacing: 12) {
            Image(systemName: "info.circle")
                .font(.system(size: 17, weight: .semibold))
                .foregroundStyle(OrbitTheme.accent)
                .frame(width: 26)
            VStack(alignment: .leading, spacing: 3) {
                Text("关于与隐私")
                    .font(.system(size: 14, weight: .medium))
                    .foregroundStyle(OrbitTheme.ink)
                Text("版本 v1.0.2 · 数据仅在本机与匿名账户间同步，不收集通讯录、位置与应用内容，仅记录你主动选择的专注意图。")
                    .font(.system(size: 11))
                    .foregroundStyle(OrbitTheme.subInk)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 4)
        }
        .padding(.vertical, 12)
        .padding(.horizontal, 10)
    }

    // MARK: - 数据操作

    private var dangerCard: some View {
        GlassCard(padding: 8) {
            VStack(spacing: 0) {
                Button {
                    showClearConfirm = true
                } label: {
                    dangerRow(title: "清除数据", systemImage: "trash")
                }
                .buttonStyle(.plain)

                if onDeleteAccount != nil {
                    Divider().background(OrbitTheme.outline)
                    Button {
                        showDeleteConfirm = true
                    } label: {
                        dangerRow(title: "注销账号", systemImage: "person.crop.circle.badge.xmark")
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }

    private func dangerRow(title: String, systemImage: String) -> some View {
        HStack(spacing: 12) {
            Image(systemName: systemImage)
                .font(.system(size: 17, weight: .semibold))
                .foregroundStyle(OrbitTheme.errorText)
                .frame(width: 26)
            Text(title)
                .font(.system(size: 14, weight: .medium))
                .foregroundStyle(OrbitTheme.errorText)
            Spacer(minLength: 4)
        }
        .padding(.vertical, 12)
        .padding(.horizontal, 10)
        .contentShape(Rectangle())
    }

    private var footerText: some View {
        Text("知止 Orbit · 懂停止，才走得远")
            .font(.system(size: 12))
            .foregroundStyle(OrbitTheme.subInk)
            .frame(maxWidth: .infinity, alignment: .center)
            .padding(.top, 8)
    }
}
