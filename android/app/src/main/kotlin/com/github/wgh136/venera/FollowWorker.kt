package com.github.wgh136.venera

import android.content.Context
import androidx.work.Constraints
import androidx.work.CoroutineWorker
import androidx.work.ExistingPeriodicWorkPolicy
import androidx.work.NetworkType
import androidx.work.PeriodicWorkRequestBuilder
import androidx.work.WorkManager
import androidx.work.WorkerParameters
import io.flutter.FlutterInjector
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.embedding.engine.dart.DartExecutor
import io.flutter.plugin.common.MethodChannel
import java.util.concurrent.TimeUnit
import kotlinx.coroutines.CompletableDeferred
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext
import kotlinx.coroutines.withTimeoutOrNull

/** The UI isolate owns the library whenever it exists. Only cold starts need another engine. */
class FollowWorker(context: Context, parameters: WorkerParameters) : CoroutineWorker(context, parameters) {
    companion object {
        private const val NAME = "revenera-follow"
        private const val CHANNEL = "revenera/follow_worker"
        private const val MINUTES = 30L

        // Only accessed on the Android main thread.
        private var ui: MethodChannel? = null
        private var running: CompletableDeferred<Boolean>? = null

        fun attach(engine: FlutterEngine): MethodChannel {
            // A newly opened UI must not race a second writer to the same library.
            running?.complete(false)
            return MethodChannel(engine.dartExecutor.binaryMessenger, CHANNEL).also { ui = it }
        }

        fun detach(channel: MethodChannel?) {
            if (ui === channel) {
                ui = null
                running?.complete(false)
            }
        }

        fun schedule(context: Context, enabled: Boolean) {
            val work = WorkManager.getInstance(context)
            if (!enabled) {
                work.cancelUniqueWork(NAME)
                return
            }
            val request = PeriodicWorkRequestBuilder<FollowWorker>(MINUTES, TimeUnit.MINUTES)
                .setConstraints(Constraints.Builder().setRequiredNetworkType(NetworkType.CONNECTED).build())
                .setInitialDelay(MINUTES, TimeUnit.MINUTES)
                .build()
            // Reopening the app must not postpone the next check.
            work.enqueueUniquePeriodicWork(NAME, ExistingPeriodicWorkPolicy.KEEP, request)
        }
    }

    override suspend fun doWork(): Result = withContext(Dispatchers.Main) {
        val alerts = FollowNotifications(applicationContext)
        if (!alerts.needsWorker) return@withContext Result.success()
        val done = CompletableDeferred<Boolean>()
        running = done
        var cold: FlutterEngine? = null
        try {
            val foreground = ui
            if (foreground != null) {
                foreground.invokeMethod("check", null, object : MethodChannel.Result {
                    override fun success(result: Any?) { done.complete(result == true) }
                    override fun error(code: String, message: String?, details: Any?) { done.complete(false) }
                    override fun notImplemented() { done.complete(false) }
                })
            } else {
                val engine = FlutterEngine(applicationContext)
                cold = engine
                val messenger = engine.dartExecutor.binaryMessenger
                MethodChannel(messenger, "revenera/follow_notifications")
                    .setMethodCallHandler(alerts::handleBackgroundCall)
                MethodChannel(messenger, "venera/method_channel").setMethodCallHandler { call, result ->
                    if (call.method == "getProxy") result.success(systemProxy()) else result.notImplemented()
                }
                MethodChannel(messenger, CHANNEL).setMethodCallHandler { call, result ->
                    if (call.method == "complete") {
                        result.success(null)
                        done.complete(call.arguments == true)
                    } else result.notImplemented()
                }
                val bundle = FlutterInjector.instance().flutterLoader().findAppBundlePath()
                engine.dartExecutor.executeDartEntrypoint(DartExecutor.DartEntrypoint(bundle, "followWorkerMain"))
            }
            val ok = withTimeoutOrNull(TimeUnit.MINUTES.toMillis(8)) { done.await() }
            if (ok == true || runAttemptCount >= 2) Result.success() else Result.retry()
        } finally {
            if (running === done) running = null
            cold?.destroy()
        }
    }
}

internal fun systemProxy(): String {
    val host = System.getProperty("http.proxyHost")
    val port = System.getProperty("http.proxyPort")
    return if (host != null && port != null) "$host:$port" else "No Proxy"
}
