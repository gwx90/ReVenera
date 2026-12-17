package com.github.wgh136.venera

import android.content.ComponentName
import android.content.Context
import android.content.pm.PackageManager
import android.content.pm.PackageManager.COMPONENT_ENABLED_STATE_DEFAULT
import android.content.pm.PackageManager.COMPONENT_ENABLED_STATE_DISABLED
import android.content.pm.PackageManager.COMPONENT_ENABLED_STATE_ENABLED
import android.content.pm.PackageManager.DONT_KILL_APP
import android.graphics.Bitmap
import android.graphics.Canvas
import android.graphics.drawable.AdaptiveIconDrawable
import android.graphics.drawable.Drawable
import android.os.Build
import androidx.core.content.ContextCompat
import androidx.core.graphics.createBitmap
import java.io.ByteArrayOutputStream

/** The package manager, not synced preferences, owns this device's selection. */
internal class LauncherIcons(private val context: Context) {
    private val pm = context.packageManager
    private val alternate = context.getString(R.string.alternate_icon_id)
    private val aliases = mapOf(
        "write" to ComponentName(context, "com.github.wgh136.venera.LauncherWrite"),
        alternate to ComponentName(context, "com.github.wgh136.venera.LauncherAlternate")
    )

    private fun enabled(id: String) = when (pm.getComponentEnabledSetting(aliases.getValue(id))) {
        COMPONENT_ENABLED_STATE_DEFAULT -> id == "write"
        COMPONENT_ENABLED_STATE_ENABLED -> true
        else -> false
    }

    fun options(): Map<String, Any> {
        // A pre-33 process can be interrupted between the two package manager calls.
        val alternateEnabled = enabled(alternate)
        val selected = if (alternateEnabled) alternate else "write"
        if (enabled("write") == alternateEnabled) select(selected)
        return mapOf(
            "selected" to selected,
            "icons" to mapOf(
                "write" to option(R.mipmap.ic_write, R.drawable.ic_write_mark),
                alternate to option(R.mipmap.ic_alternate, R.drawable.ic_alt_mark)
            )
        )
    }

    fun select(id: String?): String {
        require(id != null && id in aliases) { "Unknown launcher icon" }
        val other = if (id == "write") alternate else "write"
        val target = aliases.getValue(id)
        val previous = aliases.getValue(other)
        if (enabled(id) && !enabled(other)) return id
        if (Build.VERSION.SDK_INT >= 33) {
            pm.setComponentEnabledSettings(
                listOf(
                    PackageManager.ComponentEnabledSetting(target, COMPONENT_ENABLED_STATE_ENABLED, DONT_KILL_APP),
                    PackageManager.ComponentEnabledSetting(previous, COMPONENT_ENABLED_STATE_DISABLED, DONT_KILL_APP)
                )
            )
        } else {
            // Enable first so even a failed switch leaves a working launcher.
            val wasEnabled = enabled(id)
            pm.setComponentEnabledSetting(target, COMPONENT_ENABLED_STATE_ENABLED, DONT_KILL_APP)
            try {
                pm.setComponentEnabledSetting(previous, COMPONENT_ENABLED_STATE_DISABLED, DONT_KILL_APP)
            } catch (failure: RuntimeException) {
                if (!wasEnabled && enabled(other)) {
                    pm.setComponentEnabledSetting(target, COMPONENT_ENABLED_STATE_DISABLED, DONT_KILL_APP)
                }
                throw failure
            }
        }
        check(enabled(id) && !enabled(other)) { "Launcher did not apply icon" }
        return id
    }

    private fun option(iconId: Int, fallbackMaskId: Int): Map<String, ByteArray> {
        val icon = requireNotNull(ContextCompat.getDrawable(context, iconId))
        // Preview the launcher's actual monochrome layer on Android 13+.
        val monochrome = if (Build.VERSION.SDK_INT >= 33) {
            (icon as? AdaptiveIconDrawable)?.monochrome
        } else null
        val mask = monochrome ?: requireNotNull(ContextCompat.getDrawable(context, fallbackMaskId))
        val fullLayer = monochrome != null || (iconId == R.mipmap.ic_alternate && alternate == "classic")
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
