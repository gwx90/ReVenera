package com.github.wgh136.venera

import android.Manifest
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.net.Uri
import android.os.Build
import android.util.AtomicFile
import android.util.Base64
import androidx.core.app.NotificationCompat
import androidx.core.content.edit
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import org.json.JSONObject
import java.io.File
import java.security.MessageDigest
import java.security.SecureRandom
import javax.crypto.Mac
import javax.crypto.spec.SecretKeySpec

/** Implemented only by the public FCM application's source set. */
internal interface FcmPairing {
    fun importPair(uri: Uri, data: Map<*, *>, done: (Boolean) -> Unit)
    fun forgetClient()
}

internal class FollowNotifications(private val context: Context) {
    companion object {
        fun pairingFile(context: Context) = File(context.noBackupFilesDir, "revenera_push.json")
        const val OPEN_ACTIVITY = "com.github.wgh136.venera.FollowUpdates"
        private const val CHANNEL = "follow_updates"
        private const val NOTIFICATION_ID = 1001
        private const val PREVIEW_ID = 1002
        private const val DELIVERED = -1
        private const val MAX_EVENTS = 64
        private val eventIdPattern = Regex("[0-9a-f]{32}")

        private val countPattern = Regex("0|[1-9][0-9]{0,2}")
        private val signaturePattern = Regex("[0-9a-f]{64}")
        private val secretPattern = Regex("[0-9a-fA-F]{64}")

        // The Flutter channel and the messaging service run on different threads.
        private val lock = Any()
    }

    private val prefs = context.getSharedPreferences("follow_notifications", Context.MODE_PRIVATE)
    private val manager = context.getSystemService(NotificationManager::class.java)
    private val optedIn get() = prefs.getBoolean("enabled", false)
    val enabled get() = optedIn && allowed()

    val needsPermission: Boolean
        get() = Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU &&
            context.checkSelfPermission(Manifest.permission.POST_NOTIFICATIONS) != PackageManager.PERMISSION_GRANTED

    private fun allowed(): Boolean {
        if (needsPermission || !manager.areNotificationsEnabled()) return false
        return Build.VERSION.SDK_INT < Build.VERSION_CODES.O ||
            manager.getNotificationChannel(CHANNEL)?.importance != NotificationManager.IMPORTANCE_NONE
    }

    private fun ensureChannel() {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            manager.createNotificationChannel(NotificationChannel(
                CHANNEL, context.getString(R.string.follow_updates_channel),
                NotificationManager.IMPORTANCE_DEFAULT
            ))
        }
    }

    private val pairFile get() = pairingFile(context)
    val hasPairing get() = pairFile.exists()
    private val paused get() = prefs.getBoolean("localOnly", false)
    private val pending get() = prefs.getBoolean("pendingRemoval", false)
    private fun compatible(pair: Map<String, String>): Boolean {
        if (pair["transport"] == "poll") return true
        if (!FollowMessaging.configured) return false
        return pair["project"] == null || pair["project"] == FollowMessaging.projectId
    }

    // A public APK installed over a private build must not unregister the
    // existing subscriptions or try to sync them using a different project.
    val needsWorker get() = enabled && (paused || pairing()?.let {
        it["transport"] == "poll" || !compatible(it)
    } != false)

    private fun status(): Map<String, Any> {
        val pair = pairing()
        val allowed = allowed()
        return mapOf(
            "enabled" to (optedIn && allowed),
            "configured" to FollowMessaging.configured,
            "allowed" to allowed,
            "server" to (!paused && pair != null && compatible(pair)),
            "incompatible" to (pair != null && !compatible(pair)),
            "paired" to hasPairing,
            "scanned" to (pair?.get("pin") != null),
            "poll" to (pair?.get("transport") == "poll"),
            "endpoint" to (pair?.get("endpoint") ?: ""),
            "removing" to pending
        )
    }

    fun setEnabled(enable: Boolean): Boolean = synchronized(lock) {
        if (enable) ensureChannel()
        if (enable && allowed()) {
            prefs.edit { putBoolean("enabled", true) }
            true
        } else {
            val wasEnabled = optedIn
            val local = paused
            val removing = pending
            // Drop pending relay requests, but keep replay protection across opt-outs.
            val delivered = eventIds().filter { prefs.getInt(it, DELIVERED) == DELIVERED }
            prefs.edit {
                clear()
                if (local) putBoolean("localOnly", true)
                if (removing) putBoolean("pendingRemoval", true)
                if (delivered.isNotEmpty()) putString("ids", delivered.joinToString(","))
                delivered.forEach { putInt(it, DELIVERED) }
            }
            manager.cancel(NOTIFICATION_ID)
            manager.cancel(PREVIEW_ID)
            if (wasEnabled && !paused && pairing()?.get("transport") != "poll") FollowMessaging.unregister()
            false
        }
    }

    // Zero is an explicit preview, positive values are pending update counts.
    // Bound both together so neither an offline relay nor a replay grows storage.
    private fun eventIds() = prefs.getString("ids", null)?.split(',').orEmpty()

    private fun record(id: String, count: Int, remoteUpdate: Boolean = false) {
        val ids = eventIds().toMutableList()
        ids.remove(id)
        ids.add(id)
        prefs.edit {
            if (remoteUpdate) putBoolean("remoteUpdate", true)
            putInt(id, count)
            if (ids.size > MAX_EVENTS) remove(ids.removeAt(0))
            putString("ids", ids.joinToString(","))
        }
    }

    fun prepare(id: String, count: Int, reply: (String?) -> Unit) {
        synchronized(lock) {
            if (!eventIdPattern.matches(id) || count < 0 || !enabled ||
                !FollowMessaging.configured || prefs.contains(id)
            ) return reply(null)
            record(id, count)
        }
        FollowMessaging.register { fid ->
            reply(fid?.takeIf { enabled && prefs.getInt(id, DELIVERED) >= 0 })
        }
    }

    fun registration(reply: (String?) -> Unit) {
        if (!FollowMessaging.configured || !enabled || paused) return reply(null)
        val pair = pairing()
        if (pair != null && (pair["transport"] == "poll" || !compatible(pair))) {
            return reply(null)
        }
        FollowMessaging.register { fid -> reply(fid?.takeIf { enabled }) }
    }

    fun fingerprint(reply: (String?) -> Unit) {
        registration { fid ->
            reply(fid?.let {
                MessageDigest.getInstance("SHA-256").digest(it.toByteArray(Charsets.UTF_8))
                    .joinToString("") { byte -> "%02x".format(byte) }
            })
        }
    }

    // Legacy FCM files stay byte-for-byte unchanged. A scanned Docker installation
    // gets a separate random ID, so it never inherits another server's consent.
    private fun pairing(): Map<String, String>? = synchronized(lock) {
        runCatching {
            if (!hasPairing) return null
            val json = JSONObject(pairFile.readText(Charsets.UTF_8))
            val scanned = listOf("endpoint", "pin", "secret", "transport", "registration")
            val names = when (json.optString("transport")) {
                "poll" -> scanned
                "fcm" -> scanned + "project"
                "" -> listOf("endpoint", "certPem", "secret")
                else -> return null
            }
            val fields = names.associateWith { key ->
                val value = json.opt(key) as? String ?: return null
                if (value.isBlank()) return null
                value
            }
            fields.takeIf { secretPattern.matches(it.getValue("secret")) }
        }.getOrNull()
    }

    fun savePair(data: Any?, client: JSONObject? = null): Boolean = synchronized(lock) {
        if (hasPairing || data !is Map<*, *>) return false
        val transport = data["transport"] as? String ?: return false
        if ((transport == "fcm" && context.applicationContext is FcmPairing) != (client != null)) return false
        if (transport != "poll" && (transport != "fcm" ||
            !FollowMessaging.configured || data["project"] != FollowMessaging.projectId)) return false
        val endpoint = data["endpoint"] as? String ?: return false
        val pin = data["pin"] as? String ?: return false
        val secret = data["secret"] as? String ?: return false
        if (!endpoint.startsWith("https://") || endpoint.length > 300 ||
            !signaturePattern.matches(pin) || !signaturePattern.matches(secret)) return false
        val id = ByteArray(16).also { SecureRandom().nextBytes(it) }
        val registration = Base64.encodeToString(id, Base64.NO_WRAP or Base64.NO_PADDING or Base64.URL_SAFE)
        val json = JSONObject().put("endpoint", endpoint).put("pin", pin).put("secret", secret)
            .put("transport", transport).put("registration", registration)
        if (transport == "fcm") json.put("project", FollowMessaging.projectId)
        // Store just the approved Android fields alongside this pairing. The
        // pairing() whitelist never passes them to Dart, a relay or a backup.
        if (client != null) json.put("androidClient", client)
        val file = AtomicFile(pairFile)
        runCatching {
            val stream = file.startWrite()
            try {
                stream.write(json.toString().toByteArray(Charsets.UTF_8))
                file.finishWrite(stream)
            } catch (e: Exception) {
                file.failWrite(stream)
                throw e
            }
            hasPairing && selectServer(true)
        }.getOrDefault(false)
    }

    fun selectServer(useServer: Boolean): Boolean = synchronized(lock) {
        if (useServer && pairing()?.let(::compatible) != true) return false
        if (useServer == !paused) return true
        prefs.edit().putBoolean("localOnly", !useServer)
            .putBoolean("pendingRemoval", !useServer && hasPairing).remove("remoteUpdate").commit()
    }

    fun forgetPair(): Boolean = synchronized(lock) {
        // A manual/private FCM installation is never erased by the QR flow.
        if (!paused || pending || pairing()?.get("pin") == null) return false
        val clearClient = pairing()?.get("transport") == "fcm"
        if (!pairFile.delete()) return false
        if (clearClient) (context.applicationContext as? FcmPairing)?.forgetClient()
        true
    }

    fun handleBackgroundCall(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "status" -> result.success(status())
            "pairing" -> result.success(when {
                !paused -> pairing()?.takeIf(::compatible)
                pending -> pairing()?.plus("paused" to "true")
                else -> null
            })
            "removed" -> result.success(synchronized(lock) {
                paused && prefs.edit().remove("pendingRemoval").commit()
            })
            "show" -> {
                val args = call.arguments as? Map<*, *>
                val id = args?.get("eventId") as? String ?: ""
                val count = args?.get("count") as? Int ?: -1
                result.success(show(id, count))
            }
            else -> result.notImplemented()
        }
    }

    private fun decodeHex(hex: String) = ByteArray(hex.length / 2) { i ->
        hex.substring(i * 2, i * 2 + 2).toInt(16).toByte()
    }

    fun showRemote(data: Map<String, String>): Boolean {
        val kind = data["kind"]
        val expired = kind == "session_v1"
        if (data.size != 4 || (!expired && kind != "follow_v1")) return false
        val id = data["eventId"] ?: return false
        val rawCount = data["count"] ?: return false
        val signature = data["signature"] ?: return false
        if (!eventIdPattern.matches(id) || !countPattern.matches(rawCount) ||
            !signaturePattern.matches(signature)
        ) return false
        val count = rawCount.toInt()
        if (count > 500 || (expired && count != 0) || !enabled) return false
        val pair = pairing() ?: return false
        if (paused || pair["transport"] == "poll" || !compatible(pair)) return false
        val secret = pair["secret"] ?: return false
        val mac = Mac.getInstance("HmacSHA256")
        mac.init(SecretKeySpec(decodeHex(secret), "HmacSHA256"))
        val expected = mac.doFinal("$kind\n$id\n$rawCount".toByteArray(Charsets.UTF_8))
        if (!MessageDigest.isEqual(expected, decodeHex(signature))) return false

        return synchronized(lock) {
            if (paused || !enabled || prefs.contains(id)) return false
            post(id, count, previewViaFcm = true, remoteUpdate = count > 0 || expired, expired = expired)
        }
    }

    fun consumeRemote(): Boolean = synchronized(lock) {
        if (!prefs.getBoolean("remoteUpdate", false)) return false
        prefs.edit { remove("remoteUpdate") }
        true
    }

    // Unsigned relay messages can only redeem an event prepared by Dart.
    fun show(id: String, localCount: Int? = null): Boolean = synchronized(lock) {
        if (!eventIdPattern.matches(id) || !enabled) return false
        val saved = if (prefs.contains(id)) prefs.getInt(id, DELIVERED) else null
        val count = saved ?: localCount ?: return false
        if (count < 0) return false
        post(id, count, previewViaFcm = localCount == null, remoteUpdate = false)
    }

    private fun post(
        id: String, count: Int, previewViaFcm: Boolean, remoteUpdate: Boolean,
        expired: Boolean = false,
    ): Boolean {
        val body = when {
            expired -> context.getString(R.string.follow_session_expired)
            count > 0 -> context.resources.getQuantityString(R.plurals.follow_updates_count, count, count)
            previewViaFcm -> context.getString(R.string.follow_preview_fcm)
            else -> context.getString(R.string.follow_preview_device)
        }

        val open = Intent().setClassName(context, OPEN_ACTIVITY)
            .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_CLEAR_TOP or Intent.FLAG_ACTIVITY_SINGLE_TOP)
        val tap = PendingIntent.getActivity(context, 0, open, PendingIntent.FLAG_IMMUTABLE)
        val notification = NotificationCompat.Builder(context, CHANNEL)
            .setSmallIcon(R.drawable.ic_follow_updates)
            .setContentTitle(context.getString(R.string.follow_updates_channel))
            .setContentText(body)
            .setContentIntent(tap)
            .setAutoCancel(true)
            .build()
        try {
            ensureChannel()
            manager.notify(if (count == 0) PREVIEW_ID else NOTIFICATION_ID, notification)
        } catch (_: SecurityException) {
            // Permission can change after the initial check.
            return false
        }
        record(id, DELIVERED, remoteUpdate)
        return true
    }
}
