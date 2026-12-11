package com.orbit.app.feature.settings

import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.Checkbox
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.OutlinedTextField
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.text.input.KeyboardType
import androidx.compose.ui.text.input.PasswordVisualTransformation
import androidx.compose.ui.unit.dp
import com.orbit.app.ui.OrbitUiState
import com.orbit.app.ui.components.GhostButton
import com.orbit.app.ui.components.GlassCard
import com.orbit.app.ui.components.OrbitBackground
import com.orbit.app.ui.components.PrimaryButton
import com.orbit.app.ui.components.ScreenHeader
import com.orbit.app.ui.components.StatusPill
import com.orbit.app.ui.theme.OrbitAmber
import com.orbit.app.ui.theme.OrbitMint
import com.orbit.app.ui.theme.OrbitSubInk

@Composable
fun ConsentGate(
    busy: Boolean,
    onAccept: () -> Unit,
    onLogin: () -> Unit
) {
    var privacyAccepted by remember { mutableStateOf(false) }
    var adultConfirmed by remember { mutableStateOf(false) }
    OrbitBackground {
        Column(
            modifier = Modifier.fillMaxSize().verticalScroll(rememberScrollState()).padding(24.dp),
            verticalArrangement = Arrangement.spacedBy(16.dp)
        ) {
            Spacer(Modifier.height(24.dp))
            Text("知止 Orbit", style = MaterialTheme.typography.headlineLarge)
            Text("懂停止，才走得远", style = MaterialTheme.typography.bodyLarge, color = OrbitSubInk)
            GlassCard {
                Text("使用前，请确认你的数据边界", style = MaterialTheme.typography.titleLarge)
                Spacer(Modifier.height(8.dp))
                Text(
                    "专注功能会在你授权后读取前台应用切换与任务时间，不读取消息、视频标题或应用内内容。" +
                        "手机号绑定与实名认证是独立可选功能，需分别授权。",
                    style = MaterialTheme.typography.bodyMedium
                )
                Spacer(Modifier.height(12.dp))
                ConsentCheck(
                    checked = privacyAccepted,
                    onChange = { privacyAccepted = it },
                    text = "我已阅读并同意《隐私政策》（consent-v1），了解账户、任务与事件数据的用途"
                )
                ConsentCheck(
                    checked = adultConfirmed,
                    onChange = { adultConfirmed = it },
                    text = "我确认已年满 18 周岁；实名结果为未成年人时将停止惩罚性任务"
                )
                Spacer(Modifier.height(12.dp))
                PrimaryButton(
                    text = if (busy) "正在创建账户…" else "同意并开始",
                    enabled = privacyAccepted && adultConfirmed && !busy,
                    onClick = onAccept
                )
            }
            GhostButton(text = "已有账户？使用手机号登录", onClick = onLogin)
        }
    }
}

@Composable
private fun ConsentCheck(checked: Boolean, onChange: (Boolean) -> Unit, text: String) {
    Row(verticalAlignment = Alignment.CenterVertically, modifier = Modifier.fillMaxWidth()) {
        Checkbox(checked = checked, onCheckedChange = onChange)
        Text(text, style = MaterialTheme.typography.bodyMedium, modifier = Modifier.weight(1f))
    }
}

@Composable
fun PhoneLoginScreen(
    state: OrbitUiState,
    onBack: () -> Unit,
    onRequestCode: (String) -> Unit,
    onLogin: (String, Boolean, Boolean) -> Unit
) {
    var phone by remember { mutableStateOf("") }
    var code by remember { mutableStateOf("") }
    var privacyAccepted by remember { mutableStateOf(false) }
    var adultConfirmed by remember { mutableStateOf(false) }
    val challenge = state.smsChallenge
    AccountScaffold(title = "手机号登录", onBack = onBack) {
        GlassCard {
            Text("恢复你的云端账户", style = MaterialTheme.typography.titleMedium)
            Spacer(Modifier.height(8.dp))
            OutlinedTextField(
                value = phone,
                onValueChange = { phone = it },
                label = { Text("手机号（中国大陆可输入 11 位）") },
                keyboardOptions = KeyboardOptions(keyboardType = KeyboardType.Phone),
                enabled = challenge == null,
                modifier = Modifier.fillMaxWidth()
            )
            Spacer(Modifier.height(8.dp))
            GhostButton(
                text = if (challenge == null) "获取验证码" else "重新获取需等待冷却",
                enabled = !state.busy && phone.isNotBlank() && challenge == null,
                onClick = { onRequestCode(phone) }
            )
            challenge?.let {
                Spacer(Modifier.height(8.dp))
                Text("验证码已发送至 ${it.phoneMask}", color = OrbitSubInk)
                if (it.testMode) {
                    Text(
                        "测试短信模式：验证码 ${it.testCode}，未发送真实短信",
                        color = OrbitAmber,
                        style = MaterialTheme.typography.bodyMedium
                    )
                }
                OutlinedTextField(
                    value = code,
                    onValueChange = { value -> if (value.length <= 6) code = value },
                    label = { Text("6 位验证码") },
                    keyboardOptions = KeyboardOptions(keyboardType = KeyboardType.Number),
                    modifier = Modifier.fillMaxWidth()
                )
                ConsentCheck(privacyAccepted, { privacyAccepted = it }, "新账户需同意隐私政策；已有账户登录不会重复创建")
                ConsentCheck(adultConfirmed, { adultConfirmed = it }, "我确认已年满 18 周岁")
                PrimaryButton(
                    text = if (state.busy) "登录中…" else "验证并登录",
                    enabled = code.length == 6 && privacyAccepted && adultConfirmed && !state.busy,
                    onClick = { onLogin(code, privacyAccepted, adultConfirmed) }
                )
            }
        }
    }
}

@Composable
fun AccountScreen(
    state: OrbitUiState,
    onBack: () -> Unit,
    onRequestCode: (String) -> Unit,
    onBind: (String) -> Unit,
    onRealName: (String, String, Boolean) -> Unit
) {
    var phone by remember { mutableStateOf("") }
    var code by remember { mutableStateOf("") }
    var name by remember { mutableStateOf("") }
    var idNumber by remember { mutableStateOf("") }
    var identityConsent by remember { mutableStateOf(false) }
    val profile = state.profile
    val challenge = state.smsChallenge
    val realName = profile?.realName

    AccountScaffold(title = "账户与实名认证", onBack = onBack) {
        GlassCard {
            Text("手机号绑定", style = MaterialTheme.typography.titleMedium)
            Spacer(Modifier.height(8.dp))
            if (profile?.phoneBound == true) {
                Row(verticalAlignment = Alignment.CenterVertically) {
                    Text(profile.phoneMask ?: "已绑定", modifier = Modifier.weight(1f))
                    StatusPill("已绑定", OrbitMint)
                }
                Text("绑定不会清空匿名账户的光子、任务或流水。", color = OrbitSubInk)
            } else {
                OutlinedTextField(
                    value = phone,
                    onValueChange = { phone = it },
                    label = { Text("手机号") },
                    keyboardOptions = KeyboardOptions(keyboardType = KeyboardType.Phone),
                    enabled = challenge == null,
                    modifier = Modifier.fillMaxWidth()
                )
                Spacer(Modifier.height(8.dp))
                GhostButton(
                    text = "获取绑定验证码",
                    enabled = !state.busy && phone.isNotBlank() && challenge == null,
                    onClick = { onRequestCode(phone) }
                )
                challenge?.let {
                    Text("已发送至 ${it.phoneMask}", color = OrbitSubInk)
                    if (it.testMode) Text("测试模式验证码：${it.testCode}（未发送短信）", color = OrbitAmber)
                    OutlinedTextField(
                        value = code,
                        onValueChange = { value -> if (value.length <= 6) code = value },
                        label = { Text("6 位验证码") },
                        keyboardOptions = KeyboardOptions(keyboardType = KeyboardType.Number),
                        modifier = Modifier.fillMaxWidth()
                    )
                    PrimaryButton(
                        text = "验证并绑定",
                        enabled = code.length == 6 && !state.busy,
                        onClick = { onBind(code) }
                    )
                }
            }
        }

        GlassCard {
            Text("实名认证", style = MaterialTheme.typography.titleMedium)
            Spacer(Modifier.height(6.dp))
            when (realName?.status) {
                "verified" -> {
                    StatusPill(if (realName.testMode) "测试已认证" else "已认证", OrbitMint)
                    Text("${realName.nameMask ?: "-"} · ${realName.idNumberMask ?: "-"}")
                    if (realName.isMinor == true) {
                        Text("未成年人保护已开启，不能启动惩罚性任务。", color = OrbitAmber)
                    }
                }
                "pending" -> Text("供应商核验中，请稍后刷新。", color = OrbitAmber)
                else -> {
                    Text(
                        "姓名与证件号仅用于本次供应商核验；服务端不保存原文，只保存掩码、状态和供应商凭证号。",
                        style = MaterialTheme.typography.bodyMedium,
                        color = OrbitSubInk
                    )
                    if (realName?.status == "failed") {
                        Text("上次核验未通过：${realName.failureCode ?: "请核对信息"}", color = OrbitAmber)
                    }
                    OutlinedTextField(
                        value = name,
                        onValueChange = { name = it },
                        label = { Text("姓名") },
                        modifier = Modifier.fillMaxWidth()
                    )
                    OutlinedTextField(
                        value = idNumber,
                        onValueChange = { idNumber = it },
                        label = { Text("证件号码") },
                        visualTransformation = PasswordVisualTransformation(),
                        modifier = Modifier.fillMaxWidth()
                    )
                    ConsentCheck(
                        identityConsent,
                        { identityConsent = it },
                        "我单独同意将上述信息加密传输给已配置的实名供应商用于本次核验"
                    )
                    PrimaryButton(
                        text = if (state.busy) "核验中…" else "提交实名认证",
                        enabled = profile?.phoneBound == true && name.length >= 2 &&
                            idNumber.length >= 4 && identityConsent && !state.busy,
                        onClick = { onRealName(name, idNumber, true) }
                    )
                    if (profile?.phoneBound != true) Text("请先绑定手机号。", color = OrbitSubInk)
                }
            }
            if (realName?.testMode == true) {
                Text("当前为测试供应商，不构成真实身份核验。", color = OrbitAmber)
            }
        }
    }
}

@Composable
private fun AccountScaffold(
    title: String,
    onBack: () -> Unit,
    content: @Composable () -> Unit
) {
    OrbitBackground {
        Column(Modifier.fillMaxSize().verticalScroll(rememberScrollState()).padding(bottom = 24.dp)) {
            ScreenHeader(title, onBack)
            Column(
                modifier = Modifier.padding(horizontal = 20.dp),
                verticalArrangement = Arrangement.spacedBy(14.dp)
            ) { content() }
        }
    }
}
