package com.github.wgh136.venera

import android.app.Activity
import android.app.ActivityManager
import android.app.ActivityManager.TaskDescription
import android.content.ComponentName
import android.content.Context
import android.content.pm.PackageManager
import android.content.pm.PackageManager.COMPONENT_ENABLED_STATE_DEFAULT
import android.content.pm.PackageManager.COMPONENT_ENABLED_STATE_DISABLED
import android.content.pm.PackageManager.COMPONENT_ENABLED_STATE_ENABLED
import android.content.pm.PackageManager.DONT_KILL_APP
import android.content.res.Resources
import android.graphics.Bitmap
import android.graphics.Canvas
import android.graphics.drawable.AdaptiveIconDrawable
import android.graphics.drawable.Drawable
import android.os.Build
import androidx.core.content.ContextCompat
import androidx.core.graphics.createBitmap
import androidx.core.graphics.drawable.toBitmap
import java.io.ByteArrayOutputStream

/** The package manager, not synced preferences, owns this device's selection. */
internal class LauncherIcons(private val context: Activity) {
    private val pm = context.packageManager
    private val hasDragon = context.getString(R.string.alternate_icon_id) == "dragon"
    private val preferences by lazy {
        context.getSharedPreferences("launcher_icons", Context.MODE_PRIVATE)
    }
    private val aliases = mapOf(
        "write" to ComponentName(context, "com.github.wgh136.venera.LauncherWrite"),
        "classic" to ComponentName(context, "com.github.wgh136.venera.LauncherAlternate"),
        "dragon" to ComponentName(context, "com.github.wgh136.venera.LauncherDragon")
    )

    private fun enabled(id: String) = when (pm.getComponentEnabledSetting(aliases.getValue(id))) {
        COMPONENT_ENABLED_STATE_DEFAULT -> id == "write"
        COMPONENT_ENABLED_STATE_ENABLED -> true
        else -> false
    }

    private fun current(): String = when {
        hasDragon && enabled("dragon") -> "dragon"
        enabled("classic") -> "classic"
        else -> "write"
    }

    private var taskIcon: Pair<Int, Bitmap>? = null

    // Launcher3's task cache can ignore resource IDs and fall back to the
    // task root (MainActivity). Supply a bitmap and reuse it across title changes.
    @Suppress("DEPRECATION")
    fun taskDescription(source: TaskDescription?): TaskDescription {
        val icon = when (current()) {
            "dragon" -> R.mipmap.ic_alternate
            "classic" -> R.mipmap.ic_launcher
            else -> R.mipmap.ic_write
        }
        val label = source?.label ?: context.applicationInfo.loadLabel(pm).toString()
        val color = source?.primaryColor ?: 0
        val bitmap = taskIcon?.takeIf { it.first == icon }?.second ?: run {
            val size = context.getSystemService(ActivityManager::class.java).launcherLargeIconSize
            val drawable = requireNotNull(ContextCompat.getDrawable(context, icon))
            drawable.toBitmap(size, size).also { taskIcon = icon to it }
        }
        return TaskDescription(label, bitmap, color)
    }

    // Android chooses the starting window before Flutter loads.
    fun syncSplashTheme(): Boolean {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.S) return false
        val theme = when (current()) {
            "dragon" -> R.style.AlternateLaunchTheme
            "classic" -> R.style.ClassicLaunchTheme
            else -> Resources.ID_NULL
        }
        context.splashScreen.setSplashScreenTheme(theme)
        return theme != Resources.ID_NULL
    }

    fun unlockDragon(): Map<String, Any> {
        check(hasDragon) { "Icon unavailable" }
        preferences.edit().putBoolean("dragon", true).apply()
        return options()
    }

    fun options(): Map<String, Any> {
        val selected = current()
        // Preserve the selection if the launcher state survived a restore.
        if (selected == "dragon" && !preferences.getBoolean("dragon", false)) {
            preferences.edit().putBoolean("dragon", true).apply()
        }
        // Repair interrupted pre-33 switches and upgrades to a build without the artwork.
        if (aliases.keys.any { enabled(it) != (it == selected) }) select(selected)
        val icons = linkedMapOf(
            "write" to option(R.mipmap.ic_write, R.drawable.ic_write_mark),
            "classic" to option(R.mipmap.ic_launcher, R.mipmap.ic_launcher_monochrome)
        )
        if (hasDragon && preferences.getBoolean("dragon", false)) {
            icons["dragon"] = option(R.mipmap.ic_alternate, R.drawable.ic_alt_mark)
        }
        return mapOf("selected" to selected, "icons" to icons, "hasDragon" to hasDragon)
    }

    fun select(id: String?): String {
        require(id != null && id in aliases) { "Unknown launcher icon" }
        require(id != "dragon" || (hasDragon && preferences.getBoolean("dragon", false))) {
            "Icon unavailable"
        }
        val previous = aliases.keys.filter { it != id && enabled(it) }
        val wasEnabled = enabled(id)
        val target = aliases.getValue(id)
        if (!wasEnabled || previous.isNotEmpty()) {
            if (Build.VERSION.SDK_INT >= 33) {
                pm.setComponentEnabledSettings(
                    (listOf(id) + previous).map { key ->
                        PackageManager.ComponentEnabledSetting(
                            aliases.getValue(key),
                            if (key == id) COMPONENT_ENABLED_STATE_ENABLED else COMPONENT_ENABLED_STATE_DISABLED,
                            DONT_KILL_APP
                        )
                    }
                )
            } else {
                // Enable first so even a failed switch leaves a working launcher.
                pm.setComponentEnabledSetting(target, COMPONENT_ENABLED_STATE_ENABLED, DONT_KILL_APP)
                try {
                    for (key in previous) {
                        pm.setComponentEnabledSetting(
                            aliases.getValue(key), COMPONENT_ENABLED_STATE_DISABLED, DONT_KILL_APP
                        )
                    }
                } catch (failure: RuntimeException) {
                    if (!wasEnabled && previous.any(::enabled)) {
                        pm.setComponentEnabledSetting(target, COMPONENT_ENABLED_STATE_DISABLED, DONT_KILL_APP)
                    }
                    throw failure
                }
            }
        }
        check(aliases.keys.all { enabled(it) == (it == id) }) { "Launcher did not apply icon" }
        syncSplashTheme()
        return id
    }

    private fun option(iconId: Int, fallbackMaskId: Int): Map<String, ByteArray> {
        val icon = requireNotNull(ContextCompat.getDrawable(context, iconId))
        // Preview the launcher's actual monochrome layer on Android 13+.
        val monochrome = if (Build.VERSION.SDK_INT >= 33) {
            (icon as? AdaptiveIconDrawable)?.monochrome
        } else null
        val mask = monochrome ?: requireNotNull(ContextCompat.getDrawable(context, fallbackMaskId))
        val fullLayer = monochrome != null || iconId == R.mipmap.ic_launcher
        return mapOf("image" to preview(icon), "mask" to preview(mask, fullLayer))
    }

    private fun preview(drawable: Drawable, adaptiveLayer: Boolean = false): ByteArray {
        val size = 240
        // Standalone 108dp layers have an 18dp bleed on each side of the visible 72dp.
        val bleed = if (adaptiveLayer) size / 4 else 0
        val bitmap = createBitmap(size, size)
        drawable.setBounds(-bleed, -bleed, size + bleed, size + bleed)
        drawable.draw(Canvas(bitmap))
        val output = ByteArrayOutputStream()
        bitmap.compress(Bitmap.CompressFormat.PNG, 100, output)
        bitmap.recycle()
        return output.toByteArray()
    }
}
