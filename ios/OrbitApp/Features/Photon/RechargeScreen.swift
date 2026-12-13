import SwiftUI
import Foundation

/// 「充值光子」页：档位与支付方式选择、下单、联调测试确认与订单记录。
struct RechargeScreen: View {
    @ObservedObject var vm: OrbitViewModel

    let onBack: (() -> Void)?

    @State private var selectedProductId: String?
    @State private var selectedMethod: String = "alipay"
    @State private var agreedToTerms = false
    @State private var testAction: PaymentOrderActionDto?

    init(vm: OrbitViewModel, onBack: (() -> Void)? = nil) {
        self.vm = vm
        self.onBack = onBack
    }

    // MARK: - 派生数据

    private var products: [PaymentProductDto] {
        vm.paymentCatalog?.products ?? []
    }

    private var methods: [PaymentMethodDto] {
        vm.paymentCatalog?.methods ?? []
    }

    private var effectiveProductId: String? {
        if let selectedProductId,
           products.contains(where: { $0.productId == selectedProductId }) {
            return selectedProductId
        }
        return products.first?.productId
    }

    private var effectiveMethod: String {
        if methods.contains(where: { $0.method == selectedMethod && $0.enabled }) {
            return selectedMethod
        }
        return methods.first(where: { $0.enabled })?.method ?? selectedMethod
    }

    private func priceText(_ cents: Int) -> String {
        String(format: "¥%.2f", Double(cents) / 100.0)
    }

    private func methodLabel(_ method: String) -> String {
        switch method {
        case "alipay": return "支付宝"
        case "wechat": return "微信支付"
        default: return method
        }
    }

    private func statusLabel(_ status: String) -> String {
        switch status {
        case "PENDING", "INIT", "CREATED": return "待支付"
        case "PAID", "SUCCESS", "SUCCEEDED": return "已支付"
        case "CLOSED", "CANCELLED", "CANCELED": return "已关闭"
        case "EXPIRED": return "已过期"
        case "FAILED": return "支付失败"
        default: return status
        }
    }

    // MARK: - 页面

    var body: some View {
        OrbitBackground {
            ScrollView {
                VStack(spacing: 0) {
                    ScreenHeader(title: "充值光子", onBack: onBack)

                    VStack(alignment: .leading, spacing: 16) {
                        if let notice = vm.notice {
                            noticeCard(notice)
                        }

                        if let action = testAction {
                            testConfirmCard(action)
                        }

                        productCard
                        methodCard
                        termsCheckbox

                        PrimaryButton(
                            text: vm.busy ? "提交中…" : "确认充值",
                            enabled: agreedToTerms && effectiveProductId != nil && !vm.busy
                        ) {
                            Task { await submit() }
                        }

                        ordersCard
                    }
                    .padding(.horizontal, 20)
                    .padding(.top, 4)
                    .padding(.bottom, 28)
                }
            }
        }
        .task { await vm.loadPaymentData() }
    }

    // MARK: - 操作

    private func submit() async {
        guard agreedToTerms, !vm.busy, let productId = effectiveProductId else { return }
        guard let action = await vm.createOrder(productId: productId, method: effectiveMethod) else {
            testAction = nil
            return
        }
        if action.testMode || action.paymentUrl?.isEmpty == false {
            testAction = action
        } else {
            testAction = nil
        }
    }

    private func confirmTestOrder() async {
        guard let orderId = testAction?.order.orderId else { return }
        await vm.confirmOrder(id: orderId)
        testAction = nil
    }

    // MARK: - 卡片

    private func noticeCard(_ text: String) -> some View {
        HStack(spacing: 10) {
            Image(systemName: "checkmark.circle.fill")
                .font(.system(size: 18))
                .foregroundStyle(OrbitTheme.mintText)
            Text(text)
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(OrbitTheme.ink)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 4)
            Button {
                vm.dismissNotice()
            } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(OrbitTheme.subInk)
            }
            .buttonStyle(.plain)
        }
        .padding(14)
        .background(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .fill(OrbitTheme.mint.opacity(0.14))
        )
    }

    private func testConfirmCard(_ action: PaymentOrderActionDto) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Image(systemName: "flask.fill")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(OrbitTheme.amberText)
                Text("联调测试模式")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(OrbitTheme.ink)
            }
            Text("联调测试模式：订单已创建，点击模拟支付成功")
                .font(.system(size: 13))
                .foregroundStyle(OrbitTheme.subInk)
                .fixedSize(horizontal: false, vertical: true)
            Text("订单号 \(action.order.orderNo)")
                .font(.system(size: 11))
                .foregroundStyle(OrbitTheme.subInk)
            PrimaryButton(text: vm.busy ? "处理中…" : "模拟支付成功", enabled: !vm.busy) {
                Task { await confirmTestOrder() }
            }
        }
        .padding(16)
        .background(
            RoundedRectangle(cornerRadius: 20, style: .continuous)
                .fill(OrbitTheme.amber.opacity(0.12))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 20, style: .continuous)
                .stroke(OrbitTheme.amber.opacity(0.35), lineWidth: 1)
        )
    }

    private var productCard: some View {
        GlassCard(padding: 16) {
            VStack(alignment: .leading, spacing: 10) {
                Text("选择档位")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(OrbitTheme.ink)

                if products.isEmpty {
                    Text("暂无可充值档位，请稍后重试。")
                        .font(.system(size: 13))
                        .foregroundStyle(OrbitTheme.subInk)
                } else {
                    ForEach(products, id: \.productId) { product in
                        let selected = effectiveProductId == product.productId
                        Button {
                            selectedProductId = product.productId
                        } label: {
                            HStack(spacing: 10) {
                                VStack(alignment: .leading, spacing: 4) {
                                    Text(product.name)
                                        .font(.system(size: 14, weight: .semibold))
                                        .foregroundStyle(OrbitTheme.ink)
                                    Text("\(product.photonAmount) 光子")
                                        .font(.system(size: 12))
                                        .foregroundStyle(OrbitTheme.subInk)
                                }
                                Spacer(minLength: 4)
                                Text(priceText(product.amountCents))
                                    .font(.system(size: 15, weight: .semibold))
                                    .foregroundStyle(OrbitTheme.accent)
                                Image(systemName: selected ? "checkmark.circle.fill" : "circle")
                                    .font(.system(size: 16))
                                    .foregroundStyle(selected ? OrbitTheme.accent : OrbitTheme.outline)
                            }
                            .padding(.vertical, 10)
                            .padding(.horizontal, 12)
                            .background(
                                RoundedRectangle(cornerRadius: 14, style: .continuous)
                                    .fill(selected ? OrbitTheme.primaryContainer.opacity(0.55)
                                                   : OrbitTheme.surfaceVariant.opacity(0.7))
                            )
                        }
                        .buttonStyle(.plain)
                        .contentShape(Rectangle())
                    }
                }
            }
        }
    }

    private var methodCard: some View {
        GlassCard(padding: 16) {
            VStack(alignment: .leading, spacing: 10) {
                Text("支付方式")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(OrbitTheme.ink)

                if methods.isEmpty {
                    Text("暂无可用支付方式，请稍后重试。")
                        .font(.system(size: 13))
                        .foregroundStyle(OrbitTheme.subInk)
                } else {
                    ForEach(methods, id: \.method) { item in
                        let selected = effectiveMethod == item.method
                        Button {
                            selectedMethod = item.method
                        } label: {
                            HStack(spacing: 10) {
                                Image(systemName: item.method == "alipay" ? "a.circle.fill"
                                                 : item.method == "wechat" ? "message.circle.fill"
                                                 : "creditcard")
                                    .font(.system(size: 17))
                                    .foregroundStyle(OrbitTheme.accent)
                                Text(methodLabel(item.method))
                                    .font(.system(size: 14, weight: .medium))
                                    .foregroundStyle(OrbitTheme.ink)
                                Spacer(minLength: 4)
                                Image(systemName: selected ? "checkmark.circle.fill" : "circle")
                                    .font(.system(size: 16))
                                    .foregroundStyle(selected ? OrbitTheme.accent : OrbitTheme.outline)
                            }
                            .padding(.vertical, 8)
                            .padding(.horizontal, 12)
                            .opacity(item.enabled ? 1 : 0.45)
                            .background(
                                RoundedRectangle(cornerRadius: 14, style: .continuous)
                                    .fill(selected ? OrbitTheme.primaryContainer.opacity(0.55)
                                                   : OrbitTheme.surfaceVariant.opacity(0.7))
                            )
                        }
                        .buttonStyle(.plain)
                        .contentShape(Rectangle())
                        .disabled(!item.enabled)
                    }
                }
            }
        }
    }

    private var termsCheckbox: some View {
        Button {
            agreedToTerms.toggle()
        } label: {
            HStack(spacing: 8) {
                Image(systemName: agreedToTerms ? "checkmark.square.fill" : "square")
                    .font(.system(size: 17))
                    .foregroundStyle(agreedToTerms ? OrbitTheme.accent : OrbitTheme.subInk)
                Text("我已阅读并同意《服务条款》与《隐私政策》")
                    .font(.system(size: 12))
                    .foregroundStyle(OrbitTheme.subInk)
                    .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 0)
            }
        }
        .buttonStyle(.plain)
        .contentShape(Rectangle())
    }

    private var ordersCard: some View {
        GlassCard(padding: 16) {
            VStack(alignment: .leading, spacing: 10) {
                Text("充值订单")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(OrbitTheme.ink)

                if vm.paymentOrders.isEmpty {
                    Text("暂无充值订单。")
                        .font(.system(size: 13))
                        .foregroundStyle(OrbitTheme.subInk)
                } else {
                    ForEach(Array(vm.paymentOrders.prefix(10)), id: \.orderId) { order in
                        HStack(alignment: .top, spacing: 10) {
                            VStack(alignment: .leading, spacing: 4) {
                                Text(methodLabel(order.method))
                                    .font(.system(size: 14, weight: .medium))
                                    .foregroundStyle(OrbitTheme.ink)
                                Text(order.orderNo)
                                    .font(.system(size: 11))
                                    .foregroundStyle(OrbitTheme.subInk)
                                    .lineLimit(1)
                                Text("\(order.photonAmount) 光子")
                                    .font(.system(size: 11))
                                    .foregroundStyle(OrbitTheme.subInk)
                            }
                            Spacer(minLength: 4)
                            VStack(alignment: .trailing, spacing: 4) {
                                Text(priceText(order.amountCents))
                                    .font(.system(size: 14, weight: .semibold))
                                    .foregroundStyle(OrbitTheme.accent)
                                Text(statusLabel(order.status))
                                    .font(.system(size: 11, weight: .medium))
                                    .foregroundStyle(
                                        order.status == "PAID" || order.status == "SUCCESS"
                                            ? OrbitTheme.mintText : OrbitTheme.amberText
                                    )
                            }
                        }
                        .padding(.vertical, 5)
                    }
                }
            }
        }
    }
}
