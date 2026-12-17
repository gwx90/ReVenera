package com.github.wgh136.venera

/** Local-only builds have neither Firebase classes nor Firebase components. */
internal object FollowMessaging {
    const val configured = false
    const val projectId = ""
    fun register(reply: (String?) -> Unit) = reply(null)
    fun unregister() = Unit
}
