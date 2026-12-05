package com.comunidad.agro.agroquimicos

import android.content.Context

/** Barrera persistente antes de entrar al controlador nativo. */
internal class WhisperVulkanGuard(
    private val read: () -> String?,
    private val write: (String?) -> Boolean,
) {
    fun begin(): Boolean = synchronized(lock) {
        when (read()) {
            "active", "disabled" -> {
                write("disabled")
                false
            }
            else -> write("active")
        }
    }

    fun complete(ok: Boolean) = synchronized(lock) {
        if (read() == "active") write(if (ok) null else "disabled")
    }

    val disabled: Boolean get() = read() == "disabled"

    companion object {
        private val lock = Any()
        private const val KEY = "vulkan_52a939a"

        fun forApp(context: Context): WhisperVulkanGuard {
            val prefs = context.getSharedPreferences("voice_backend", Context.MODE_PRIVATE)
            return WhisperVulkanGuard(
                read = { prefs.getString(KEY, null) },
                write = { prefs.edit().putString(KEY, it).commit() },
            )
        }
    }
}
