package com.grv.qr_barcode_toolkit

import android.content.Intent
import android.net.Uri
import android.net.wifi.WifiNetworkSuggestion
import android.os.Build
import android.os.Bundle
import android.provider.Settings
import androidx.annotation.RequiresApi
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.File

/**
 * Besides hosting Flutter, this activity does a few small Android-only jobs for
 * the Dart side (see lib/services/native_bridge.dart):
 *  - switches to the Scan tab when the home-screen widget or launcher
 *    shortcut is tapped while the app is already open;
 *  - saves a scanned Wi-Fi network through Android's own confirmation screen;
 *  - receives an image shared from another app (WhatsApp, Gallery...) so the
 *    app can read a QR code from it.
 */
class MainActivity : FlutterActivity() {
    companion object {
        /** Sent by the home-screen widget and the launcher shortcut. */
        const val ACTION_OPEN_SCAN = "com.grv.qr_barcode_toolkit.OPEN_SCAN"
    }

    private var channel: MethodChannel? = null
    private var sharedImagePath: String? = null

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        handleShare(intent)
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        setIntent(intent)
        if (handleShare(intent)) channel?.invokeMethod("sharedImage", null)
        if (intent.action == ACTION_OPEN_SCAN) channel?.invokeMethod("openScan", null)
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        val ch = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "qr_toolkit/native")
        channel = ch
        ch.setMethodCallHandler { call, result ->
            when (call.method) {
                "takeSharedImage" -> {
                    val path = sharedImagePath
                    sharedImagePath = null
                    result.success(path)
                }
                "addWifi" -> {
                    if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
                        addWifi(
                            call.argument<String>("ssid"),
                            call.argument<String>("password"),
                            call.argument<String>("security"),
                            result,
                        )
                    } else {
                        result.success(false)
                    }
                }
                "openWifiSettings" -> {
                    try {
                        startActivity(Intent(Settings.ACTION_WIFI_SETTINGS))
                        result.success(true)
                    } catch (e: Exception) {
                        result.success(false)
                    }
                }
                else -> result.notImplemented()
            }
        }
    }

    /** Copies a shared image into the cache so Dart can read it by path. */
    private fun handleShare(intent: Intent?): Boolean {
        if (intent?.action != Intent.ACTION_SEND) return false
        if (intent.type?.startsWith("image/") != true) return false
        return try {
            @Suppress("DEPRECATION")
            val uri: Uri? = if (Build.VERSION.SDK_INT >= 33) {
                intent.getParcelableExtra(Intent.EXTRA_STREAM, Uri::class.java)
            } else {
                intent.getParcelableExtra(Intent.EXTRA_STREAM)
            }
            if (uri == null) return false
            val target = File(cacheDir, "shared_scan_image")
            contentResolver.openInputStream(uri)?.use { input ->
                target.outputStream().use { output -> input.copyTo(output) }
            } ?: return false
            sharedImagePath = target.absolutePath
            true
        } catch (e: Exception) {
            false
        }
    }

    /**
     * Android 11+: shows the system "Save network?" screen. WEP is not
     * supported by this API, and a bad password length throws, so both
     * answer false and Dart falls back to copying the password.
     */
    @RequiresApi(Build.VERSION_CODES.R)
    private fun addWifi(
        ssid: String?,
        password: String?,
        security: String?,
        result: MethodChannel.Result,
    ) {
        if (ssid.isNullOrEmpty()) {
            result.success(false)
            return
        }
        val sec = (security ?: "").uppercase()
        val pw = password ?: ""
        try {
            val builder = WifiNetworkSuggestion.Builder().setSsid(ssid)
            when {
                sec == "WEP" -> {
                    result.success(false)
                    return
                }
                sec == "NOPASS" || sec.isEmpty() || pw.isEmpty() -> Unit
                sec == "SAE" || sec == "WPA3" -> builder.setWpa3Passphrase(pw)
                else -> builder.setWpa2Passphrase(pw)
            }
            val intent = Intent(Settings.ACTION_WIFI_ADD_NETWORKS).apply {
                putParcelableArrayListExtra(
                    Settings.EXTRA_WIFI_NETWORK_LIST,
                    arrayListOf(builder.build()),
                )
            }
            startActivity(intent)
            result.success(true)
        } catch (e: Exception) {
            result.success(false)
        }
    }
}
