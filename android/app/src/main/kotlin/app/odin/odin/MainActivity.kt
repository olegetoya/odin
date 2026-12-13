package app.odin.odin

import android.content.ComponentName
import android.content.pm.PackageManager
import android.os.Build
import android.os.SystemClock
import android.provider.Settings
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "odin/identity")
            .setMethodCallHandler { call, result ->
                if (call.method != "setLauncherIcon") {
                    result.notImplemented()
                } else {
                    val icon = call.arguments as? String
                    if (icon == null || icon !in launcherIcons) {
                        result.error("invalid-icon", null, null)
                    } else {
                        try {
                            setLauncherIcon(icon)
                            result.success(null)
                        } catch (error: RuntimeException) {
                            result.error("launcher-icon", error.message, null)
                        }
                    }
                }
            }
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "odin/stopwatch")
            .setMethodCallHandler { call, result ->
                if (call.method != "read") {
                    result.notImplemented()
                } else {
                    val boot = Settings.Global.getInt(contentResolver, Settings.Global.BOOT_COUNT, -1)
                    result.success(if (boot < 0) null else listOf(boot, SystemClock.elapsedRealtime()))
                }
            }
    }

    private val launcherIcons = listOf("Standard") +
        listOf("Emerald", "Sapphire", "Amethyst", "Crimson", "Amber", "Arctic", "Rose", "Silver")
            .flatMap { listOf(it + "Dark", it + "Light") }

    private fun setLauncherIcon(selected: String) {
        // The default alias stays available on systems without atomic switching.
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.TIRAMISU) return
        val changes = launcherIcons.mapNotNull { icon ->
            val component = ComponentName(packageName, "$packageName.Launcher$icon")
            val state = when {
                icon == "Standard" && icon == selected -> PackageManager.COMPONENT_ENABLED_STATE_DEFAULT
                icon == selected -> PackageManager.COMPONENT_ENABLED_STATE_ENABLED
                icon == "Standard" -> PackageManager.COMPONENT_ENABLED_STATE_DISABLED
                else -> PackageManager.COMPONENT_ENABLED_STATE_DEFAULT
            }
            if (packageManager.getComponentEnabledSetting(component) == state) null
            else PackageManager.ComponentEnabledSetting(component, state, PackageManager.DONT_KILL_APP)
        }
        if (changes.isNotEmpty()) packageManager.setComponentEnabledSettings(changes)
    }
}
