package ir.dastresa.dastresa_mobile

import android.content.ComponentName
import android.content.Intent
import android.content.pm.PackageManager
import android.provider.Settings
import android.view.WindowManager
import com.ryanheise.audioservice.AudioServiceActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : AudioServiceActivity() {
    companion object {
        private const val LAUNCHER_CHANNEL = "ir.dastresa.dastresa_mobile/launcher"
        private const val SECURITY_CHANNEL = "ir.dastresa.dastresa_mobile/security"
        private const val LAUNCHER_ALIAS = "ir.dastresa.dastresa_mobile.LauncherAlias"
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, LAUNCHER_CHANNEL)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "isLauncherEnabled" -> {
                        val component = ComponentName(this, LAUNCHER_ALIAS)
                        val state = packageManager.getComponentEnabledSetting(component)
                        result.success(state == PackageManager.COMPONENT_ENABLED_STATE_ENABLED)
                    }
                    "setLauncherEnabled" -> {
                        val rawEnabled = call.argument<Any?>("enabled")
                        if (rawEnabled !is Boolean) {
                            result.error("INVALID_ARG", "Expected boolean 'enabled'", null)
                            return@setMethodCallHandler
                        }
                        val enabled = rawEnabled
                        val component = ComponentName(this, LAUNCHER_ALIAS)
                        val newState = if (enabled) {
                            PackageManager.COMPONENT_ENABLED_STATE_ENABLED
                        } else {
                            PackageManager.COMPONENT_ENABLED_STATE_DISABLED
                        }
                        packageManager.setComponentEnabledSetting(
                            component,
                            newState,
                            PackageManager.DONT_KILL_APP,
                        )
                        result.success(enabled)
                    }
                    "openHomeSettings" -> {
                        try {
                            val intent = Intent(Settings.ACTION_HOME_SETTINGS).apply {
                                addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                            }
                            startActivity(intent)
                            result.success(true)
                        } catch (_: Exception) {
                            result.success(false)
                        }
                    }
                    else -> result.notImplemented()
                }
            }

        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, SECURITY_CHANNEL)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "setSecureScreen" -> {
                        val rawEnabled = call.argument<Any?>("enabled")
                        if (rawEnabled !is Boolean) {
                            result.error("INVALID_ARG", "Expected boolean 'enabled'", null)
                            return@setMethodCallHandler
                        }
                        runOnUiThread {
                            if (rawEnabled) {
                                window.addFlags(WindowManager.LayoutParams.FLAG_SECURE)
                            } else {
                                window.clearFlags(WindowManager.LayoutParams.FLAG_SECURE)
                            }
                            result.success(rawEnabled)
                        }
                    }
                    else -> result.notImplemented()
                }
            }
    }
}
