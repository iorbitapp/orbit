import SwiftUI

/// 账号与安全：手机号绑定、实名认证（对齐 Android AccountScreen）
struct AccountScreen: View {
    @ObservedObject var vm: OrbitViewModel
    let onBack: (() -> Void)?

    @State private var phone = ""
    @State private var code = ""
    @State private var realName = ""
    @State private var idNumber = ""

    var body: some View {
        OrbitBackground {
            ScrollView {
                VStack(spacing: 16) {
                    ScreenHeader(title: "账号与安全", subtitle: "绑定手机号后可用手机号登录", onBack: onBack)

                    GlassCard {
                        Text("手机号").font(.headline)
                        if let profile = vm.profile, profile.phoneBound {
                            Label(profile.phoneMask ?? "已绑定", systemImage: "checkmark.shield.fill")
                                .foregroundColor(OrbitTheme.mintText)
                        } else {
                            Text("尚未绑定手机号").foregroundColor(OrbitTheme.subInk)
                            TextField("请输入手机号", text: $phone)
                                .keyboardType(.phonePad)
                                .textFieldStyle(.roundedBorder)
                            PrimaryButton(text: vm.busy ? "发送中…" : "获取验证码", enabled: !phone.isEmpty && !vm.busy) {
                                Task { await vm.requestPhoneCode(phone, login: false) }
                            }
                            if let challenge = vm.smsChallenge {
                                TextField("验证码", text: $code)
                                    .keyboardType(.numberPad)
                                    .textFieldStyle(.roundedBorder)
                                if challenge.testMode, let testCode = challenge.testCode {
                                    Text("测试验证码：\(testCode)").font(.caption).foregroundColor(OrbitTheme.amberText)
                                }
                                PrimaryButton(text: "确认绑定", enabled: !code.isEmpty && !vm.busy) {
                                    Task {
                                        await vm.bindPhone(code: code)
                                        code = ""
                                    }
                                }
                            }
                        }
                    }

                    GlassCard {
                        Text("实名认证").font(.headline)
                        let status = vm.profile?.realName.status ?? "unverified"
                        HStack {
                            Image(systemName: status == "verified" ? "checkmark.seal.fill" : "seal")
                            Text(status == "verified" ? "已完成实名" : "未完成实名")
                        }
                        .foregroundColor(status == "verified" ? OrbitTheme.mintText : OrbitTheme.subInk)

                        if status != "verified" {
                            TextField("姓名", text: $realName)
                                .textFieldStyle(.roundedBorder)
                            TextField("身份证号", text: $idNumber)
                                .textFieldStyle(.roundedBorder)
                            Text("仅在测试环境模拟，不会上传真实证件信息。")
                                .font(.caption).foregroundColor(OrbitTheme.subInk)
                            PrimaryButton(text: "提交实名", enabled: !realName.isEmpty && !idNumber.isEmpty && !vm.busy) {
                                Task {
                                    await vm.verifyRealName(name: realName, idNumber: idNumber)
                                    realName = ""
                                    idNumber = ""
                                }
                            }
                        }
                    }

                    if let error = vm.errorMessage {
                        Text(error).font(.caption).foregroundColor(OrbitTheme.errorText)
                    }
                    Spacer(minLength: 24)
                }
                .padding(20)
            }
        }
        .task { if vm.profile == nil { vm.profile = try? await vm.api.accountProfile() } }
    }
}

/// 会员订阅（对齐 Android SubscriptionScreen）
struct SubscriptionScreen: View {
    @ObservedObject var vm: OrbitViewModel
    let onBack: (() -> Void)?

    var body: some View {
        OrbitBackground {
            ScrollView {
                VStack(spacing: 16) {
                    ScreenHeader(title: "会员订阅", onBack: onBack)
                    GlassCard {
                        Text(vm.subscription?.active == true ? "Orbit Pro 已激活" : "免费版")
                            .font(.title3).fontWeight(.semibold)
                        Text("当前方案：\(vm.subscription?.plan ?? "free")")
                            .foregroundColor(OrbitTheme.subInk)
                        if let expires = vm.subscription?.expiresAt {
                            Text("有效期至：\(expires)").font(.caption).foregroundColor(OrbitTheme.subInk)
                        }
                        if vm.subscription?.testMode == true {
                            Text("联调测试模式").font(.caption).foregroundColor(OrbitTheme.amberText)
                        }
                    }
                    GlassCard {
                        Text("订阅说明").font(.headline)
                        Text("Android 版通过 Google Play 订阅；iOS 版订阅能力待接入 StoreKit 2，当前保留免费版功能。")
                            .foregroundColor(OrbitTheme.subInk)
                    }
                    Spacer(minLength: 24)
                }
                .padding(20)
            }
        }
        .task { vm.subscription = try? await vm.api.subscription() }
    }
}

/// 专注结果页（对齐 Android ResultScreen）
struct ResultScreen: View {
    let result: SessionResultDto
    let onDone: () -> Void

    var body: some View {
        OrbitBackground {
            ScrollView {
                VStack(spacing: 16) {
                    ScreenHeader(title: "本次结算")
                    GlassCard {
                        Text(result.status == "SETTLED" ? "专注完成" : "任务已结束")
                            .font(.title2).fontWeight(.semibold)
                        Text("扣除 \(result.deducted) · 返还 \(result.released) · 奖励 \(result.rewarded)")
                            .foregroundColor(OrbitTheme.subInk)
                        Divider()
                        HStack {
                            Text("结算前").frame(maxWidth: .infinity)
                            Text("结算后").frame(maxWidth: .infinity)
                        }
                        HStack {
                            Text("\(result.before?.available ?? 0)").frame(maxWidth: .infinity)
                            Text("\(result.after?.available ?? 0)").frame(maxWidth: .infinity)
                        }
                        .font(.title3).fontWeight(.medium)
                        if let reason = result.protectionReason {
                            Text("保护原因：\(reason)").font(.caption).foregroundColor(OrbitTheme.amberText)
                        }
                    }
                    PrimaryButton(text: "完成", action: onDone)
                    Spacer(minLength: 24)
                }
                .padding(20)
            }
        }
    }
}
