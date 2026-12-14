package lk.lia.vpn

import android.content.Context
import java.text.SimpleDateFormat
import java.util.Date
import java.util.Locale
import java.util.UUID

/**
 * SharedPreferences wrapper.
 *
 * Only the agent token is sensitive; everything here lives in the app's private
 * storage. No traffic history is stored — just today's byte counter for the cap.
 */
class Prefs(context: Context) {

    private val sp = context.applicationContext
        .getSharedPreferences(FILE, Context.MODE_PRIVATE)

    var agentUrl: String
        get() = sp.getString(KEY_AGENT, "http://10.0.2.2:8787") ?: ""
        set(value) = sp.edit().putString(KEY_AGENT, value.trim().trimEnd('/')).apply()

    var token: String
        get() = sp.getString(KEY_TOKEN, "") ?: ""
        set(value) = sp.edit().putString(KEY_TOKEN, value.trim()).apply()

    var nodeId: String
        get() = sp.getString(KEY_NODE, "auto") ?: "auto"
        set(value) = sp.edit().putString(KEY_NODE, value).apply()

    var dataSaver: Boolean
        get() = sp.getBoolean(KEY_SAVER, true)
        set(value) = sp.edit().putBoolean(KEY_SAVER, value).apply()

    var dailyCapMb: Int
        get() = sp.getInt(KEY_CAP, 1024)
        set(value) = sp.edit().putInt(KEY_CAP, value).apply()

    var manualConfig: String
        get() = sp.getString(KEY_MANUAL, "") ?: ""
        set(value) = sp.edit().putString(KEY_MANUAL, value.trim()).apply()

    var lastExitIp: String
        get() = sp.getString(KEY_EXIT, "") ?: ""
        set(value) = sp.edit().putString(KEY_EXIT, value).apply()

    var lteLockActive: Boolean
        get() = sp.getBoolean(KEY_LTE_ON, false)
        set(value) = sp.edit().putBoolean(KEY_LTE_ON, value).apply()

    var savedNetworkMode: Int
        get() = sp.getInt(KEY_LTE_MODE, -1)
        set(value) = sp.edit().putInt(KEY_LTE_MODE, value).apply()

    var autoWeakLock: Boolean
        get() = sp.getBoolean(KEY_AUTO_WEAK, false)
        set(value) = sp.edit().putBoolean(KEY_AUTO_WEAK, value).apply()

    var restoreOnExit: Boolean
        get() = sp.getBoolean(KEY_LTE_RESTORE, true)
        set(value) = sp.edit().putBoolean(KEY_LTE_RESTORE, value).apply()

    var todayDate: String
        get() = sp.getString(KEY_DAY, "") ?: ""
        set(value) = sp.edit().putString(KEY_DAY, value).apply()

    var todayBytes: Long
        get() = sp.getLong(KEY_BYTES, 0L)
        set(value) = sp.edit().putLong(KEY_BYTES, value).apply()

    val deviceId: String
        get() {
            val existing = sp.getString(KEY_DEVICE, null)
            if (existing != null && existing.isNotBlank()) return existing
            val fresh = UUID.randomUUID().toString()
            sp.edit().putString(KEY_DEVICE, fresh).apply()
            return fresh
        }

    /** Adds bytes to today's counter, rolling over at midnight. Returns the new total. */
    fun addUsage(bytes: Long): Long {
        val today = SimpleDateFormat("yyyy-MM-dd", Locale.US).format(Date())
        if (today != todayDate) {
            todayDate = today
            todayBytes = 0L
        }
        val total = todayBytes + bytes
        todayBytes = total
        return total
    }

    fun resetUsage() {
        todayDate = ""
        todayBytes = 0L
    }

    private companion object {
        const val FILE = "lia_vpn"
        const val KEY_AGENT = "agent_url"
        const val KEY_TOKEN = "agent_token"
        const val KEY_NODE = "node_id"
        const val KEY_SAVER = "data_saver"
        const val KEY_CAP = "daily_cap_mb"
        const val KEY_MANUAL = "manual_config"
        const val KEY_EXIT = "last_exit_ip"
        const val KEY_LTE_ON = "lte_lock_on"
        const val KEY_LTE_MODE = "lte_saved_mode"
        const val KEY_LTE_RESTORE = "lte_restore_on_exit"
        const val KEY_AUTO_WEAK = "lte_auto_weak"
        const val KEY_DAY = "usage_day"
        const val KEY_BYTES = "usage_bytes"
        const val KEY_DEVICE = "device_id"
    }
}
