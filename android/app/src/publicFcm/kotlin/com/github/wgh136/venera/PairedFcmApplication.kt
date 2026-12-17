package com.github.wgh136.venera

import android.app.Application
import android.net.Uri
import android.os.Handler
import android.os.Looper
import android.util.AtomicFile
import com.google.firebase.FirebaseApp
import com.google.firebase.FirebaseOptions
import org.json.JSONObject

/** Public FCM packages have no compiled project, service credentials or default relay. */
class PairedFcmApplication : Application(), FcmPairing {
    override fun onCreate() {
        super.onCreate()
        // Android may start the process directly for a data message, without an Activity.
        val file = FollowNotifications.pairingFile(this)
        if (!file.exists()) return
        runCatching {
            val pair = JSONObject(AtomicFile(file).readFully().toString(Charsets.UTF_8))
            if (pair.optString("transport") == "fcm") {
                initialize(pair.getString("project"), pair.getJSONObject("androidClient"))
            }
        }
    }

    override fun importPair(uri: Uri, data: Map<*, *>, done: (Boolean) -> Unit) {
        val project = data["project"] as? String ?: return done(false)
        val notifications = FollowNotifications(this)
        Thread {
            // Never copy the selected file into app storage or log its contents.
            val client = runCatching { readClient(uri, project) }.getOrNull()
            Handler(Looper.getMainLooper()).post {
                if (client == null || notifications.hasPairing || FollowMessaging.configured) {
                    done(false)
                    return@post
                }
                val saved = runCatching {
                    initialize(project, client)
                    notifications.savePair(data, client)
                }.getOrDefault(false)
                if (!saved) runCatching { FirebaseApp.getInstance().delete() }
                done(saved)
            }
        }.start()
    }

    private fun readClient(uri: Uri, project: String): JSONObject {
        require(uri.scheme == "content")
        val config = requireNotNull(contentResolver.openInputStream(uri)).use { input ->
            val buffer = ByteArray(256 * 1024 + 1)
            var count = 0
            while (count < buffer.size) {
                val n = input.read(buffer, count, buffer.size - count)
                if (n <= 0) break
                count += n
            }
            require(count in 1 until buffer.size)
            JSONObject(String(buffer, 0, count, Charsets.UTF_8))
        }
        require(!config.has("private_key") && config.optString("type") != "service_account")
        val info = config.getJSONObject("project_info")
        require(info.getString("project_id") == project)
        val clients = config.getJSONArray("client")
        val client = (0 until clients.length()).map { clients.getJSONObject(it) }.single {
            it.optJSONObject("client_info")?.optJSONObject("android_client_info")
                ?.optString("package_name") == packageName
        }
        return JSONObject()
            .put("sender", info.getString("project_number"))
            .put("appId", client.getJSONObject("client_info").getString("mobilesdk_app_id"))
            .put("apiKey", client.getJSONArray("api_key").getJSONObject(0).getString("current_key"))
    }

    private fun initialize(project: String, client: JSONObject) {
        val sender = client.getString("sender")
        val appId = client.getString("appId")
        val key = client.getString("apiKey")
        require(project.matches(Regex("[a-z][a-z0-9-]{4,28}[a-z0-9]")))
        require(sender.matches(Regex("[0-9]+")))
        require(appId.matches(Regex("1:$sender:android:[0-9a-fA-F]+")))
        require(key.matches(Regex("A[\\w-]{38}")))
        val options = FirebaseOptions.Builder()
            .setProjectId(project)
            .setGcmSenderId(sender)
            .setApplicationId(appId)
            .setApiKey(key)
            .build()
        FirebaseApp.initializeApp(this, options)
    }

    override fun forgetClient() {
        if (!FollowMessaging.configured) return
        FollowMessaging.unregister()
        FirebaseApp.getInstance().delete()
    }
}
