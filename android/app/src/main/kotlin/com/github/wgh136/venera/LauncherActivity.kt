package com.github.wgh136.venera

import android.app.Activity
import android.app.ActivityManager
import android.content.ComponentName
import android.content.Intent
import android.os.Bundle

/**
 * Android can finish a task rooted at a disabled alias even with DONT_KILL_APP.
 * Give Flutter a stable task root and never forward external extras or deep links.
 */
class LauncherActivity : Activity() {
    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        val main = ComponentName(this, MainActivity::class.java)
        val launch = Intent.makeMainActivity(main)
            .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_RESET_TASK_IF_NEEDED)
        // On a restored task Android can skip the persisted splash theme. Only
        // rebuild a lone, process-dead launcher root, never a live Flutter UI,
        // a notification/deep link or a task hosting a picker.
        if (!MainActivity.startedInProcess && LauncherIcons(this).syncSplashTheme() &&
            hasDormantLauncherRoot(main)
        ) {
            launch.addFlags(Intent.FLAG_ACTIVITY_CLEAR_TASK)
        }
        startActivity(launch)
        finish()
    }

    private fun hasDormantLauncherRoot(main: ComponentName): Boolean =
        getSystemService(ActivityManager::class.java).appTasks.any { task ->
            val info = try {
                task.taskInfo
            } catch (_: IllegalArgumentException) {
                // The user removed this task after we obtained the list.
                return@any false
            }
            info.numActivities == 1 && info.baseIntent.component == main &&
                info.baseIntent.action == Intent.ACTION_MAIN &&
                info.baseIntent.hasCategory(Intent.CATEGORY_LAUNCHER)
        }
}
