package com.comunidad.agro.agroquimicos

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

    private companion object {
        val lock = Any()
    }
}
