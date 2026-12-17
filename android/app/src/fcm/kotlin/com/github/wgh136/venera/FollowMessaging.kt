package com.github.wgh136.venera

import android.annotation.SuppressLint
import android.content.Context
import android.content.Intent
import android.os.Handler
import android.os.Looper
import com.google.firebase.FirebaseApp
import com.google.firebase.installations.FirebaseInstallations
import com.google.firebase.messaging.FirebaseMessaging
import com.google.firebase.messaging.FirebaseMessagingService
import com.google.firebase.messaging.RemoteMessage

internal object FollowMessaging {
    val configured get() = projectId.isNotEmpty()
    val projectId get() = runCatching { FirebaseApp.getInstance().options.projectId }.getOrNull().orEmpty()
    private val main = Handler(Looper.getMainLooper())
    private val timeout = Runnable { finish(null) }
    private var pending: Registration? = null

    private class Registration {
        val replies = mutableListOf<(String?) -> Unit>()
    }

    fun register(reply: (String?) -> Unit) {
        pending?.let {
            it.replies.add(reply)
            return
        }
        val request = Registration()
        request.replies.add(reply)
        pending = request
        main.postDelayed(timeout, 10_000)
        try {
            // A cached registration need not trigger another onRegistered.
            FirebaseMessaging.getInstance().register()
                .onSuccessTask {
                    FirebaseInstallations.getInstance().id
                }
                .addOnCompleteListener { task ->
                    if (request === pending) finish(if (task.isSuccessful) task.result else null)
                }
        } catch (_: RuntimeException) {
            finish(null)
        }
    }

    fun registered(context: Context) {
        main.post {
            // Opt-out can race an in-flight registration that hadn't reached FCM yet.
            if (!FollowNotifications(context).enabled) {
                unregister()
            }
        }
    }

    private fun finish(fid: String?) {
        val request = pending ?: return
        pending = null
        main.removeCallbacks(timeout)
        request.replies.forEach { it(fid?.takeIf(String::isNotBlank)) }
        request.replies.clear()
    }

    fun unregister() {
        finish(null)
        // Local opt-out does not depend on connectivity or Play services.
        runCatching { FirebaseMessaging.getInstance().unregister() }
    }
}

// The token refresh callback checked by older lint versions is superseded by onRegistered.
@SuppressLint("MissingFirebaseInstanceTokenRefresh")
class FollowMessagingService : FirebaseMessagingService() {
    override fun onRegistered(fid: String) {
        FollowMessaging.registered(applicationContext)
    }

    override fun handleIntent(intent: Intent) {
        // The SDK would display a notification payload in the background before
        // onMessageReceived. Only allow data messages through that path.
        if (intent.extras?.let { RemoteMessage(it).notification } != null) return
        super.handleIntent(intent)
    }

    override fun onMessageReceived(message: RemoteMessage) {
        if (message.notification != null) return
        val data = message.data
        val eventId = data["eventId"] ?: return
        val notifications = FollowNotifications(applicationContext)
        if (data.size == 1) notifications.show(eventId)
        else notifications.showRemote(data)
    }
}
