package com.brusk.app.tv

import android.os.Bundle
import androidx.activity.ComponentActivity
import androidx.activity.compose.setContent
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.ui.Modifier
import androidx.navigation.compose.NavHost
import androidx.navigation.compose.composable
import androidx.navigation.compose.rememberNavController
import androidx.tv.material3.ExperimentalTvMaterial3Api
import androidx.tv.material3.MaterialTheme
import androidx.tv.material3.Typography
import androidx.tv.material3.darkColorScheme
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.text.font.Font
import androidx.compose.runtime.*
import androidx.compose.ui.unit.dp
import androidx.compose.ui.graphics.Color
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.background
import androidx.compose.ui.Alignment
import androidx.compose.ui.platform.LocalLayoutDirection
import androidx.compose.ui.unit.LayoutDirection
import android.content.SharedPreferences
import com.brusk.app.tv.ui.DashboardScreen
import com.brusk.app.tv.ui.MovieDetailScreen
import com.brusk.app.tv.ui.PlayerScreen
import com.brusk.app.tv.ui.VodPlayerScreen
import com.brusk.app.tv.ui.MultiViewScreen
import com.brusk.app.tv.data.TvChannel
import com.brusk.app.R
import android.content.Context
import android.view.WindowManager
import android.util.Base64
import com.aptabase.Aptabase

// Safe Base64 helpers — avoids all route-breaking characters
private fun b64Encode(value: String): String =
    Base64.encodeToString(value.toByteArray(Charsets.UTF_8), Base64.URL_SAFE or Base64.NO_WRAP or Base64.NO_PADDING)

private fun b64Decode(value: String): String =
    String(Base64.decode(value, Base64.URL_SAFE or Base64.NO_WRAP or Base64.NO_PADDING), Charsets.UTF_8)

class TvMainActivity : ComponentActivity() {
    @OptIn(ExperimentalTvMaterial3Api::class)
    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        window.addFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
        
        try {
            Aptabase.instance.initialize(applicationContext, "A-EU-6309896811")
            Aptabase.instance.trackEvent("app_started_tv")
            com.brusk.app.tv.data.RtdbRepository().postAnalyticsEvent("app_open", context = applicationContext)
        } catch (e: Exception) {
            android.util.Log.e("Aptabase", "Failed to initialize Aptabase", e)
        }
        com.brusk.app.GlobalProxyBypass.apply() // Enforce proxy bypass for ExoPlayer and native HTTP
        // Start the MyTV link refresh while the dashboard is still loading, so
        // the first channel of a cold start does not pay the backend round trip
        // out of its own playback start-up time.
        com.brusk.player.MyTvLinks.warmUp()
        
        val sharedPrefs = getSharedPreferences("FlutterSharedPreferences", Context.MODE_PRIVATE)
        Thread.setDefaultUncaughtExceptionHandler { thread, throwable ->
            val trace = android.util.Log.getStackTraceString(throwable)
            sharedPrefs.edit().putString("last_crash", trace).commit()
            System.exit(2)
        }

        setContent {
            val context = androidx.compose.ui.platform.LocalContext.current
            val prefs = remember { com.brusk.app.tv.data.AppPreferences(context) }
            var appLanguage by remember { mutableStateOf(prefs.appLanguage) }
            
            val lastCrash = sharedPrefs.getString("last_crash", null)

            DisposableEffect(sharedPrefs) {
                val listener = SharedPreferences.OnSharedPreferenceChangeListener { sp, key ->
                    if (key == "flutter.settings.app_lang") {
                        appLanguage = sp.getString(key, "ckb") ?: "ckb"
                    }
                }
                sharedPrefs.registerOnSharedPreferenceChangeListener(listener)
                onDispose {
                    sharedPrefs.unregisterOnSharedPreferenceChangeListener(listener)
                }
            }

            val rabarFontFamily = FontFamily(
                Font(R.font.rabar_021, weight = androidx.compose.ui.text.font.FontWeight.Normal),
                Font(R.font.rabar_021, weight = androidx.compose.ui.text.font.FontWeight.Medium),
                Font(R.font.rabar_021, weight = androidx.compose.ui.text.font.FontWeight.SemiBold),
                Font(R.font.rabar_021, weight = androidx.compose.ui.text.font.FontWeight.Bold),
                Font(R.font.rabar_021, weight = androidx.compose.ui.text.font.FontWeight.ExtraBold)
            )
            val isRtlOrKurdish = when (appLanguage.trim().lowercase()) {
                "ckb", "kmr", "ar", "ku", "kurdish sorani", "kurdish kurmanji", "arabic", "sorani", "kurmanji" -> true
                else -> false
            }
            val defaultTypography = Typography()
            val customTypography = if (isRtlOrKurdish) {
                Typography(
                    displayLarge = defaultTypography.displayLarge.copy(fontFamily = rabarFontFamily),
                    displayMedium = defaultTypography.displayMedium.copy(fontFamily = rabarFontFamily),
                    displaySmall = defaultTypography.displaySmall.copy(fontFamily = rabarFontFamily),
                    headlineLarge = defaultTypography.headlineLarge.copy(fontFamily = rabarFontFamily),
                    headlineMedium = defaultTypography.headlineMedium.copy(fontFamily = rabarFontFamily),
                    headlineSmall = defaultTypography.headlineSmall.copy(fontFamily = rabarFontFamily),
                    titleLarge = defaultTypography.titleLarge.copy(fontFamily = rabarFontFamily),
                    titleMedium = defaultTypography.titleMedium.copy(fontFamily = rabarFontFamily),
                    titleSmall = defaultTypography.titleSmall.copy(fontFamily = rabarFontFamily),
                    labelLarge = defaultTypography.labelLarge.copy(fontFamily = rabarFontFamily),
                    labelMedium = defaultTypography.labelMedium.copy(fontFamily = rabarFontFamily),
                    labelSmall = defaultTypography.labelSmall.copy(fontFamily = rabarFontFamily),
                    bodyLarge = defaultTypography.bodyLarge.copy(fontFamily = rabarFontFamily),
                    bodyMedium = defaultTypography.bodyMedium.copy(fontFamily = rabarFontFamily),
                    bodySmall = defaultTypography.bodySmall.copy(fontFamily = rabarFontFamily)
                )
            } else {
                defaultTypography
            }

            CompositionLocalProvider(LocalLayoutDirection provides LayoutDirection.Ltr) {
                MaterialTheme(
                    colorScheme = darkColorScheme(),
                    typography = customTypography
                ) {
                    Box(
                        modifier = Modifier
                            .fillMaxSize()
                            .background(MaterialTheme.colorScheme.background)
                    ) {
                    var showUpdateDialog by remember { mutableStateOf<com.brusk.app.tv.data.AppUpdateInfo?>(null) }
                    val repo = remember { com.brusk.app.tv.data.RtdbRepository() }
                    
                    LaunchedEffect(Unit) {
                        val update = repo.checkAppUpdate()
                        if (update != null && update.isActive && update.apkUrl.isNotEmpty()) {
                            val currentVersionCode = try {
                                if (android.os.Build.VERSION.SDK_INT >= android.os.Build.VERSION_CODES.P) {
                                    context.packageManager.getPackageInfo(context.packageName, 0).longVersionCode.toInt()
                                } else {
                                    context.packageManager.getPackageInfo(context.packageName, 0).versionCode
                                }
                            } catch (_: Exception) { 0 }

                            if (update.versionCode > currentVersionCode) {
                                val dismissedUrl = sharedPrefs.getString("dismissed_update_url", null)
                                if (dismissedUrl != update.apkUrl) {
                                    showUpdateDialog = update
                                }
                            }
                        }
                    }

                    val updateInfo = showUpdateDialog
                    if (updateInfo != null) {
                        androidx.compose.material3.AlertDialog(
                            onDismissRequest = { 
                                sharedPrefs.edit().putString("dismissed_update_url", updateInfo.apkUrl).apply()
                                showUpdateDialog = null 
                            },
                            title = { androidx.tv.material3.Text("New Update Available") },
                            text = { androidx.tv.material3.Text("An important update is available for BRUSK 4K. Please update for the best experience.") },
                            confirmButton = {
                                androidx.tv.material3.Button(onClick = {
                                    sharedPrefs.edit().putString("dismissed_update_url", updateInfo.apkUrl).apply()
                                    showUpdateDialog = null
                                    com.brusk.app.tv.utils.TvUpdateManager.downloadAndInstallApk(context, updateInfo.apkUrl)
                                }) {
                                    androidx.tv.material3.Text("Update Now")
                                }
                            },
                            dismissButton = {
                                androidx.tv.material3.Button(onClick = {
                                    sharedPrefs.edit().putString("dismissed_update_url", updateInfo.apkUrl).apply()
                                    showUpdateDialog = null
                                }) {
                                    androidx.tv.material3.Text("Later")
                                }
                            }
                        )
                    }

                    if (lastCrash != null) {
                        Column(
                            modifier = Modifier.fillMaxSize().background(Color.Red).padding(16.dp),
                            horizontalAlignment = Alignment.CenterHorizontally,
                            verticalArrangement = Arrangement.Center
                        ) {
                            androidx.tv.material3.Text("CRASH DETECTED", color = Color.White, style = MaterialTheme.typography.headlineLarge)
                            androidx.tv.material3.Text("Please take a photo of this and send it to the developer:", color = Color.White)
                            Spacer(Modifier.height(16.dp))
                            LazyColumn(modifier = Modifier.weight(1f).background(Color.Black.copy(alpha = 0.5f)).padding(8.dp)) {
                                item {
                                    androidx.tv.material3.Text(lastCrash, color = Color.White, style = MaterialTheme.typography.bodySmall)
                                }
                            }
                            Spacer(Modifier.height(16.dp))
                            androidx.tv.material3.Button(onClick = {
                                sharedPrefs.edit().remove("last_crash").apply()
                                System.exit(0)
                            }) {
                                androidx.tv.material3.Text("Clear Crash & Restart")
                            }
                        }
                        return@Box
                    }


                    val intentData = (context as? android.app.Activity)?.intent?.data
                    val deepLinkChannelName = intentData?.getQueryParameter("name")
                    val deepLinkStreamUrl = intentData?.getQueryParameter("url")
                    val deepLinkLogoUrl = intentData?.getQueryParameter("logo")

                    // ── Access-code gate removed ────────────────────────────
                    // There is no login screen any more: the catalogue is
                    // bundled in the APK, so the app always starts on the
                    // dashboard (or straight into a deep-linked channel).
                    val startDest = if (!deepLinkStreamUrl.isNullOrEmpty()) {
                        val encName = b64Encode(deepLinkChannelName ?: "Live")
                        val encUrl = b64Encode(deepLinkStreamUrl)
                        val encLogo = b64Encode(deepLinkLogoUrl ?: "EMPTY_LOGO")
                        "player/$encName/$encUrl/$encLogo"
                    } else "dashboard"

                    val navController = rememberNavController()

                    NavHost(navController = navController, startDestination = startDest) {
                        composable("dashboard") {
                            DashboardScreen(
                                onChannelSelected = { channel ->
                                    if (channel.url.isNullOrEmpty()) return@DashboardScreen
                                    val safeName    = if (channel.name.isNullOrEmpty()) "Unknown" else channel.name
                                    val safeUrl     = if (!channel.drmScheme.isNullOrEmpty() && !channel.drmLicense.isNullOrEmpty() && !channel.url.contains("|drmScheme=")) {
                                        "${channel.url}|drmScheme=${channel.drmScheme}&drmLicense=${channel.drmLicense}"
                                    } else {
                                        channel.url
                                    }
                                    val safeLogo    = if (channel.logo.isNullOrEmpty()) "EMPTY_LOGO" else channel.logo

                                    val encodedName = b64Encode(safeName)
                                    val encodedUrl  = b64Encode(safeUrl)
                                    val encodedLogo = b64Encode(safeLogo)

                                    val route = when {
                                        // TMDB movies → dedicated VOD player (stream extraction + source switching)
                                        channel.url.startsWith("tmdb://") -> "vod_player"
                                        // M3U VOD channels → movie detail screen
                                        channel.isMovie() -> "movie_detail"
                                        // Live TV → standard player
                                        else -> "player"
                                    }
                                    try {
                                        navController.navigate("$route/$encodedName/$encodedUrl/$encodedLogo")
                                    } catch (e: Exception) {
                                        android.util.Log.e("TvMainActivity", "Navigation failed: ${e.message}")
                                    }
                                },
                                onOpenMultiView = {
                                    navController.navigate("multiview")
                                }
                            )
                        }
                        composable("multiview") {
                            MultiViewScreen(
                                onBack = { navController.popBackStack() },
                                onOpenSinglePlayer = { channel ->
                                    val safeName = if (channel.name.isNullOrEmpty()) "Unknown" else channel.name
                                    val safeUrl = if (!channel.drmScheme.isNullOrEmpty() && !channel.drmLicense.isNullOrEmpty() && !channel.url.contains("|drmScheme=")) {
                                        "${channel.url}|drmScheme=${channel.drmScheme}&drmLicense=${channel.drmLicense}"
                                    } else {
                                        channel.url
                                    }
                                    val safeLogo = channel.logo ?: "EMPTY_LOGO"
                                    val encodedName = b64Encode(safeName)
                                    val encodedUrl = b64Encode(safeUrl)
                                    val encodedLogo = b64Encode(safeLogo)
                                    navController.navigate("player/$encodedName/$encodedUrl/$encodedLogo")
                                }
                            )
                        }
                        composable("player/{channelName}/{streamUrl}/{logoUrl}") { backStackEntry ->
                            val rawName     = try { b64Decode(backStackEntry.arguments?.getString("channelName") ?: "") } catch (_: Exception) { "Unknown" }
                            val rawUrl      = try { b64Decode(backStackEntry.arguments?.getString("streamUrl") ?: "") } catch (_: Exception) { "" }
                            val rawLogoUrl  = try { b64Decode(backStackEntry.arguments?.getString("logoUrl") ?: "") } catch (_: Exception) { "" }

                            val channelName = if (rawName == "Unknown") "" else rawName
                            val streamUrl   = if (rawUrl == "EMPTY_URL") "" else rawUrl
                            val logoUrl     = if (rawLogoUrl == "EMPTY_LOGO") null else rawLogoUrl

                            PlayerScreen(
                                channelName = channelName,
                                streamUrl = streamUrl,
                                logoUrl = logoUrl,
                                onBack = { navController.popBackStack() }
                            )
                        }
                        composable("vod_player/{channelName}/{streamUrl}/{logoUrl}") { backStackEntry ->
                            val rawName     = try { b64Decode(backStackEntry.arguments?.getString("channelName") ?: "") } catch (_: Exception) { "Unknown" }
                            val rawUrl      = try { b64Decode(backStackEntry.arguments?.getString("streamUrl") ?: "") } catch (_: Exception) { "" }
                            val rawLogoUrl  = try { b64Decode(backStackEntry.arguments?.getString("logoUrl") ?: "") } catch (_: Exception) { "" }

                            val channelName = if (rawName == "Unknown") "" else rawName
                            val streamUrl   = if (rawUrl == "EMPTY_URL") "" else rawUrl
                            val logoUrl     = if (rawLogoUrl == "EMPTY_LOGO") null else rawLogoUrl

                            VodPlayerScreen(
                                channelName = channelName,
                                streamUrl = streamUrl,
                                logoUrl = logoUrl,
                                onBack = { navController.popBackStack() }
                            )
                        }
                        composable("movie_detail/{channelName}/{streamUrl}/{logoUrl}") { backStackEntry ->
                            val rawName     = try { b64Decode(backStackEntry.arguments?.getString("channelName") ?: "") } catch (_: Exception) { "Unknown" }
                            val rawUrl      = try { b64Decode(backStackEntry.arguments?.getString("streamUrl") ?: "") } catch (_: Exception) { "" }
                            val rawLogoUrl  = try { b64Decode(backStackEntry.arguments?.getString("logoUrl") ?: "") } catch (_: Exception) { "" }

                            val channelName = if (rawName == "Unknown") "" else rawName
                            val streamUrl   = if (rawUrl == "EMPTY_URL") "" else rawUrl
                            val logoUrl     = if (rawLogoUrl == "EMPTY_LOGO") null else rawLogoUrl
                            
                            val encodedName = backStackEntry.arguments?.getString("channelName") ?: ""
                            val encodedUrl = backStackEntry.arguments?.getString("streamUrl") ?: ""
                            val encodedLogo = backStackEntry.arguments?.getString("logoUrl") ?: ""

                            MovieDetailScreen(
                                channelName = channelName,
                                streamUrl = streamUrl,
                                logoUrl = logoUrl,
                                onBack = { navController.popBackStack() },
                                onPlay = {
                                    navController.navigate("vod_player/$encodedName/$encodedUrl/$encodedLogo")
                                }
                            )
                        }
                    }
                }
            }
        }
    }
}
}
