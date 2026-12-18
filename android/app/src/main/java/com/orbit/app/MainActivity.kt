package com.orbit.app

import android.os.Bundle
import androidx.activity.ComponentActivity
import androidx.activity.compose.setContent
import androidx.activity.enableEdgeToEdge
import androidx.compose.foundation.layout.BoxWithConstraints
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.padding
import androidx.compose.material3.NavigationRail
import androidx.compose.material3.NavigationRailItem
import androidx.compose.material3.Scaffold
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.DisposableEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.unit.dp
import com.orbit.app.ui.components.LiquidGlassBottomBar
import com.orbit.app.ui.components.LiquidGlassTab
import com.orbit.app.ui.components.PhotonGlassIcon
import com.orbit.app.ui.components.ProfileGlassIcon
import com.orbit.app.ui.components.RecordsGlassIcon
import com.orbit.app.ui.components.TodayGlassIcon
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import androidx.lifecycle.viewmodel.compose.viewModel
import androidx.navigation.NavType
import androidx.navigation.compose.NavHost
import androidx.navigation.compose.composable
import androidx.navigation.compose.currentBackStackEntryAsState
import androidx.navigation.compose.rememberNavController
import androidx.navigation.navArgument
import com.orbit.app.core.platform.PlayBillingManager
import com.orbit.app.core.platform.UsageAccess
import com.orbit.app.feature.focus.FocusScreen
import com.orbit.app.feature.home.HomeScreen
import com.orbit.app.feature.photon.PhotonScreen
import com.orbit.app.feature.photon.RechargeScreen
import com.orbit.app.feature.records.RecordsScreen
import com.orbit.app.feature.relax.RelaxScreen
import com.orbit.app.feature.result.ResultScreen
import com.orbit.app.feature.settings.AccountScreen
import com.orbit.app.feature.settings.ConsentGate
import com.orbit.app.feature.settings.PhoneLoginScreen
import com.orbit.app.feature.settings.SettingsScreen
import com.orbit.app.feature.settings.SubscriptionScreen
import com.orbit.app.feature.setup.SetupScreen
import com.orbit.app.ui.OrbitViewModel
import com.orbit.app.ui.theme.OrbitTheme

class MainActivity : ComponentActivity() {
    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        enableEdgeToEdge()
        setContent { OrbitTheme { OrbitApp() } }
    }
}

private object Routes {
    const val HOME = "home"
    const val SETUP = "setup"
    const val FOCUS = "focus"
    const val RESULT = "result/{sessionId}"
    const val RECORDS = "records"
    const val PHOTON = "photon"
    const val SETTINGS = "settings"
    const val ACCOUNT = "account"
    const val SUBSCRIPTION = "subscription"
    const val RECHARGE = "recharge"
    const val RELAX = "relax"
    fun result(sessionId: String) = "result/$sessionId"
}

@Composable
private fun OrbitApp(vm: OrbitViewModel = viewModel()) {
    val state by vm.state.collectAsStateWithLifecycle()
    val navController = rememberNavController()
    val context = LocalContext.current
    val activity = context as ComponentActivity
    val backStack by navController.currentBackStackEntryAsState()
    val route = backStack?.destination?.route ?: Routes.HOME
    val usageGranted = UsageAccess.hasPermission(context)
    var showPhoneLogin by remember { mutableStateOf(false) }
    val billing = remember {
        PlayBillingManager(
            activity = activity,
            userId = vm::currentUserId,
            onVerify = vm::verifySubscription,
            onError = vm::reportError
        )
    }
    DisposableEffect(billing) { onDispose { billing.close() } }

    val tabs = listOf(
        LiquidGlassTab(Routes.HOME, "今日") { selected, label -> TodayGlassIcon(selected, label) },
        LiquidGlassTab(Routes.RECORDS, "记录") { selected, label -> RecordsGlassIcon(selected, label) },
        LiquidGlassTab(Routes.PHOTON, "光子") { selected, label -> PhotonGlassIcon(selected, label) },
        LiquidGlassTab(Routes.SETTINGS, "我的") { selected, label -> ProfileGlassIcon(selected, label) }
    )
    val rootRoutes = setOf(Routes.HOME, Routes.RECORDS, Routes.PHOTON, Routes.SETTINGS)
    val showNavigation = route in rootRoutes
    val navigateTab: (String) -> Unit = { target ->
        if (route != target) {
            navController.navigate(target) {
                popUpTo(Routes.HOME) { saveState = true }
                launchSingleTop = true
                restoreState = true
            }
        }
    }

    BoxWithConstraints(Modifier.fillMaxSize()) {
        val expanded = maxWidth >= 840.dp
        if (state.needsConsent) {
            if (showPhoneLogin) {
                PhoneLoginScreen(
                    state = state,
                    onBack = {
                        vm.clearSmsChallenge()
                        showPhoneLogin = false
                    },
                    onRequestCode = { vm.requestPhoneCode(it, login = true) },
                    onLogin = { code, consent, adult ->
                        vm.loginPhone(code, consent, adult) { showPhoneLogin = false }
                    }
                )
            } else {
                ConsentGate(
                    busy = state.busy,
                    onAccept = vm::createAnonymousAccount,
                    onLogin = { showPhoneLogin = true }
                )
            }
        } else {
            Scaffold(
                containerColor = Color.Transparent,
                bottomBar = {
                    if (showNavigation && !expanded) {
                        LiquidGlassBottomBar(
                            tabs = tabs,
                            selectedRoute = route,
                            onSelect = navigateTab
                        )
                    }
                }
            ) { padding ->
                Row(Modifier.fillMaxSize().padding(padding)) {
                    if (showNavigation && expanded) {
                        NavigationRail(containerColor = Color.White.copy(alpha = 0.9f)) {
                            tabs.forEach { tab ->
                                NavigationRailItem(
                                    selected = route == tab.route,
                                    onClick = { navigateTab(tab.route) },
                                    icon = { tab.icon(route == tab.route, tab.label) },
                                    label = { Text(tab.label) }
                                )
                            }
                        }
                    }
                    NavHost(
                        navController = navController,
                        startDestination = Routes.HOME,
                        modifier = Modifier.weight(1f)
                    ) {
                        composable(Routes.HOME) {
                            HomeScreen(
                                state = state,
                                usageGranted = usageGranted,
                                onStart = {
                                    if (state.profile?.isMinor == true) {
                                        vm.reportError("未成年人保护已开启，不能启动惩罚性任务")
                                    } else {
                                        navController.navigate(Routes.SETUP)
                                    }
                                },
                                onContinue = { navController.navigate(Routes.FOCUS) },
                                onGrantUsage = { UsageAccess.openSettings(context) },
                                onOpenRecords = { navController.navigate(Routes.RECORDS) },
                                onOpenRelax = { navController.navigate(Routes.RELAX) }
                            )
                        }
                        composable(Routes.SETUP) {
                            SetupScreen(
                                state = state,
                                onBack = { navController.popBackStack() },
                                usageGranted = usageGranted,
                                onGrantUsage = { UsageAccess.openSettings(context) },
                                onStart = vm::startSession,
                                onStarted = {
                                    navController.navigate(Routes.FOCUS) { popUpTo(Routes.HOME) }
                                },
                                onSaveRule = vm::saveAppRule,
                                onRemoveRule = vm::removeAppRule,
                                onTogglePunishment = vm::setPunishmentEnabled,
                                initialPunishment = vm.punishmentEnabled(),
                                onRecharge = { navController.navigate(Routes.RECHARGE) }
                            )
                        }
                        composable(Routes.FOCUS) {
                            FocusScreen(
                                state = state,
                                onFinished = { sessionId ->
                                    navController.navigate(Routes.result(sessionId)) {
                                        popUpTo(Routes.HOME)
                                    }
                                },
                                onExit = { vm.finishSession(exitRequested = true) },
                                onComplete = { vm.finishSession(exitRequested = false) },
                                countEvents = vm::countEvents
                            )
                        }
                        composable(
                            Routes.RESULT,
                            arguments = listOf(navArgument("sessionId") { type = NavType.StringType })
                        ) { entry ->
                            val sessionId = entry.arguments?.getString("sessionId").orEmpty()
                            ResultScreen(
                                state = state,
                                sessionId = sessionId,
                                loadSession = vm::sessionById,
                                onSubmitAppeal = vm::submitAppeal,
                                onHome = {
                                    navController.navigate(Routes.HOME) {
                                        popUpTo(Routes.HOME) { inclusive = false }
                                    }
                                },
                                onRecords = { navController.navigate(Routes.RECORDS) }
                            )
                        }
                        composable(Routes.RECORDS) {
                            RecordsScreen(
                                state = state,
                                onRefresh = vm::refreshBalances,
                                onRangeChange = vm::loadInsights
                            )
                        }
                        composable(Routes.RELAX) {
                            RelaxScreen(
                                loadConfig = { vm.relaxConfig() },
                                uploadSession = { vm.uploadRelaxSession(it) },
                                loadStats = { vm.relaxStats() },
                                onBack = { navController.popBackStack() }
                            )
                        }
                        composable(Routes.PHOTON) {
                            PhotonScreen(
                                state = state,
                                onRefresh = vm::refreshBalances,
                                onRecharge = { navController.navigate(Routes.RECHARGE) }
                            )
                        }
                        composable(Routes.RECHARGE) {
                            RechargeScreen(
                                state = state,
                                onBack = { navController.popBackStack() },
                                onLoad = vm::loadPayments,
                                onOpenAccount = { navController.navigate(Routes.ACCOUNT) },
                                onCreateOrder = vm::createPaymentOrder,
                                onRefreshOrder = vm::refreshPaymentOrder,
                                onStartPolling = vm::startPaymentPolling,
                                onStopPolling = vm::stopPaymentPolling,
                                onConfirmTestOrder = vm::confirmTestPayment,
                                onClearOrder = vm::clearCurrentPayment,
                                onBindCard = vm::startCardBinding,
                                onConfirmTestCard = vm::confirmTestCard,
                                onUnbindCard = vm::unbindCard,
                                onExternalError = vm::reportError
                            )
                        }
                        composable(Routes.SETTINGS) {
                            SettingsScreen(
                                state = state,
                                usageGranted = usageGranted,
                                onGrantUsage = { UsageAccess.openSettings(context) },
                                punishmentEnabled = vm.punishmentEnabled(),
                                onTogglePunishment = vm::setPunishmentEnabled,
                                onRefresh = vm::refresh,
                                onOpenAccount = { navController.navigate(Routes.ACCOUNT) },
                                onOpenSubscription = { navController.navigate(Routes.SUBSCRIPTION) },
                                onDeleteAccount = {
                                    vm.deleteAccount { navController.navigate(Routes.HOME) }
                                }
                            )
                        }
                        composable(Routes.ACCOUNT) {
                            AccountScreen(
                                state = state,
                                onBack = {
                                    vm.clearSmsChallenge()
                                    navController.popBackStack()
                                },
                                onRequestCode = { vm.requestPhoneCode(it, login = false) },
                                onBind = vm::bindPhone,
                                onRealName = vm::verifyRealName
                            )
                        }
                        composable(Routes.SUBSCRIPTION) {
                            SubscriptionScreen(
                                state = state,
                                onBack = { navController.popBackStack() },
                                onSubscribe = billing::purchase,
                                onRestore = billing::restorePurchases
                            )
                        }
                    }
                }
            }
        }
    }

    if (state.error != null) {
        androidx.compose.material3.AlertDialog(
            onDismissRequest = vm::clearError,
            confirmButton = {
                androidx.compose.material3.TextButton(onClick = vm::clearError) { Text("知道了") }
            },
            title = { Text("提示") },
            text = { Text(state.error ?: "") }
        )
    }
    if (state.notice != null) {
        androidx.compose.material3.AlertDialog(
            onDismissRequest = vm::clearNotice,
            confirmButton = {
                androidx.compose.material3.TextButton(onClick = vm::clearNotice) { Text("好的") }
            },
            title = { Text("知止") },
            text = { Text(state.notice ?: "") }
        )
    }
}
