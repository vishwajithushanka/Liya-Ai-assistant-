package lk.lia.vpn

import android.content.Context
import android.media.AudioManager
import android.os.Build
import android.telephony.TelephonyManager
import android.util.Log

/** Everything the UI needs to know about the radio, in one snapshot. */
data class TelephonySnapshot(
    val dataType: Int = 0,
    val voiceType: Int = 0,
    val signalDbm: Int = -1,
    val inCall: Boolean = false,
    val voLte: Boolean = false,
    val operator: String = "",
    val simReady: Boolean = false
) {
    /** True when voice is registered on LTE/NR, i.e. an LTE-only lock can still ring. */
    val voiceOnLte: Boolean
        get() = voiceType == TelephonyManager.NETWORK_TYPE_LTE ||
                voiceType == 20 // NETWORK_TYPE_NR, kept numeric for old API levels
}

/**
 * Read-only telephony helper.
 *
 * It never changes anything: it only reports network type, signal and whether
 * VoLTE looks active. Requires READ_PHONE_STATE; every read is guarded so a
 * missing permission degrades to "unknown" instead of crashing.
 */
object TelephonyMonitor {

    private const val TAG = "LiaVpn"

    fun snapshot(context: Context): TelephonySnapshot {
        val tm = context.getSystemService(Context.TELEPHONY_SERVICE) as? TelephonyManager
            ?: return TelephonySnapshot()
        val audio = context.getSystemService(Context.AUDIO_SERVICE) as? AudioManager
        val inCall = audio != null &&
                (audio.mode == AudioManager.MODE_IN_CALL || audio.mode == AudioManager.MODE_IN_COMMUNICATION)

        var dataType = 0
        var voiceType = 0
        var operator = ""
        var simReady = false
        try {
            simReady = tm.simState == TelephonyManager.SIM_STATE_READY
            operator = tm.networkOperatorName ?: ""
            dataType = tm.dataNetworkType
            voiceType = tm.voiceNetworkType
        } catch (e: SecurityException) {
            Log.w(TAG, "telephony read blocked: ${e.message}")
        } catch (e: Exception) {
            Log.w(TAG, "telephony read failed: ${e.message}")
        }

        var dbm = -1
        try {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
                val list = tm.signalStrength?.cellSignalStrengths
                if (list != null && list.isNotEmpty()) {
                    dbm = list.maxOfOrNull { it.dbm } ?: -1
                }
            }
        } catch (e: Exception) {
            // Signal strength is best effort only.
        }

        val voLte = isVoLteAvailable(tm) || voiceType == TelephonyManager.NETWORK_TYPE_LTE ||
                voiceType == 20
        return TelephonySnapshot(dataType, voiceType, dbm, inCall, voLte, operator, simReady)
    }

    private fun isVoLteAvailable(tm: TelephonyManager): Boolean {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
            return try {
                tm.isVoLteAvailable
            } catch (e: Exception) {
                false
            }
        }
        // API 26–32 has no public VoLTE getter. ImsMmTelManager is a hidden API and
        // is blocked on most builds, so we rely on the voice-network heuristic above.
        return false
    }

    fun networkName(type: Int): String = when (type) {
        TelephonyManager.NETWORK_TYPE_LTE -> "4G LTE"
        TelephonyManager.NETWORK_TYPE_NR -> "5G NR"
        TelephonyManager.NETWORK_TYPE_HSPAP,
        TelephonyManager.NETWORK_TYPE_HSPA,
        TelephonyManager.NETWORK_TYPE_HSDPA,
        TelephonyManager.NETWORK_TYPE_HSUPA,
        TelephonyManager.NETWORK_TYPE_UMTS -> "3G"
        TelephonyManager.NETWORK_TYPE_EDGE,
        TelephonyManager.NETWORK_TYPE_GPRS -> "2G"
        TelephonyManager.NETWORK_TYPE_IWLAN -> "VoWiFi"
        else -> "—"
    }

    fun signalBars(dbm: Int): Int = when {
        dbm == -1 -> 0
        dbm >= -85 -> 4
        dbm >= -95 -> 3
        dbm >= -105 -> 2
        dbm >= -115 -> 1
        else -> 0
    }
}
