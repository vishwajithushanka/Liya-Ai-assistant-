package lk.lia.vpn

import android.content.Context
import android.content.Intent
import android.net.Uri
import android.provider.Settings
import java.io.DataOutputStream

/**
 * "4G / LTE lock" helpers.
 *
 * Reality check (please keep this honest in the UI too):
 *  • Android does not let a normal app change the preferred network type.
 *    TelephonyManager.setPreferredNetworkType() is hidden and needs the
 *    signature-level MODIFY_PHONE_STATE permission.
 *  • With root we can still nudge the radio through `settings global`, and with
 *    a privileged shell (adb/Shizuku) the same command works. Support varies by
 *    OEM and modem, so every call is best effort and always reversible.
 *  • Without root the app opens the relevant system screens instead of pretending
 *    it flipped a switch.
 *
 * Calls: LTE-only has no circuit-switched fallback. Incoming calls keep working
 * only over VoLTE (IMS). The app therefore refuses to lock unless VoLTE looks
 * active, watches the radio afterwards, and restores the previous mode if voice
 * registration drops.
 */
object LteLock {

    // AOSP TelephonyManager network modes (see RILConstants).
    const val MODE_LTE_ONLY = 11
    const val MODE_LTE_WCDMA = 12
    const val MODE_NR_LTE = 24
    const val MODE_LTE_GSM_WCDMA = 9
    const val MODE_GSM_UMTS = 3

    /** Best-effort read of the current preferred mode, -1 when unknown. */
    fun currentMode(context: Context): Int = try {
        Settings.Global.getInt(context.contentResolver, KEY_MODE, -1)
    } catch (e: Exception) {
        -1
    }

    fun describeMode(mode: Int): String = when (mode) {
        MODE_LTE_ONLY -> "LTE only"
        MODE_LTE_WCDMA -> "LTE / WCDMA"
        MODE_NR_LTE -> "5G NR / LTE"
        MODE_LTE_GSM_WCDMA -> "LTE / GSM / WCDMA (auto)"
        MODE_GSM_UMTS -> "GSM / UMTS"
        -1 -> "unknown"
        else -> "mode $mode"
    }

    /** True when `su` is available and grants uid 0. Blocking — call off the main thread. */
    fun hasRoot(): Boolean = try {
        val process = Runtime.getRuntime().exec(arrayOf("su", "-c", "id"))
        try {
            val output = process.inputStream.bufferedReader().use { it.readText() }
            process.waitFor()
            output.contains("uid=0")
        } finally {
            process.destroy()
        }
    } catch (e: Exception) {
        false
    }

    private fun runRoot(commands: String): Boolean = try {
        val process = Runtime.getRuntime().exec("su")
        try {
            DataOutputStream(process.outputStream).use { out ->
                out.writeBytes(commands.trimIndent() + "\n")
                out.writeBytes("exit\n")
                out.flush()
            }
            process.waitFor() == 0
        } finally {
            process.destroy()
        }
    } catch (e: Exception) {
        false
    }

    /**
     * Writes LTE-only into the global settings and bounces mobile data so the
     * modem re-registers. Returns true when the shell accepted the command — it
     * does not guarantee the modem honoured it.
     */
    fun lockLte(slots: Int = 2): Boolean {
        val script = buildString {
            appendLine("settings put global $KEY_MODE $MODE_LTE_ONLY")
            for (slot in 1..slots) {
                appendLine("settings put global $KEY_MODE$slot $MODE_LTE_ONLY")
            }
            appendLine("svc data disable")
            appendLine("sleep 2")
            appendLine("svc data enable")
            append("echo lia-lock-done")
        }
        return runRoot(script)
    }

    /** Puts the previous mode back. Falls back to the usual LTE-preference auto mode. */
    fun restore(mode: Int, slots: Int = 2): Boolean {
        val target = if (mode >= 0) mode else MODE_LTE_GSM_WCDMA
        val script = buildString {
            appendLine("settings put global $KEY_MODE $target")
            for (slot in 1..slots) {
                appendLine("settings put global $KEY_MODE$slot $target")
            }
            appendLine("svc data disable")
            appendLine("sleep 2")
            appendLine("svc data enable")
            append("echo lia-restore-done")
        }
        return runRoot(script)
    }

    /* ------------------------------------------------------------------ *
     * Rootless fallbacks: can't switch, so open the right screen instead.
     * ------------------------------------------------------------------ */

    fun openSimSettings(context: Context) {
        val candidates = listOf(
            Intent("android.settings.NETWORK_OPERATOR_SETTINGS"),
            Intent(Settings.ACTION_WIRELESS_SETTINGS),
            Intent(Settings.ACTION_SETTINGS)
        )
        for (intent in candidates) {
            intent.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
            try {
                context.startActivity(intent)
                return
            } catch (e: Exception) {
                // try the next one
            }
        }
    }

    /** Hidden "Phone info" screen. Present on many AOSP/Qualcomm builds, blocked on others. */
    fun openRadioInfo(context: Context) {
        val intent = Intent(Intent.ACTION_MAIN).apply {
            setClassName("com.android.settings", "com.android.settings.RadioInfo")
            addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
        }
        try {
            context.startActivity(intent)
        } catch (e: Exception) {
            openSimSettings(context)
        }
    }

    /** Opens the dialer with *#*#4636#*#* pre-filled for one-tap access. */
    fun dialRadioCode(context: Context) {
        val intent = Intent(Intent.ACTION_DIAL, Uri.parse("tel:*%23*%234636%23*%23"))
            .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
        try {
            context.startActivity(intent)
        } catch (e: Exception) {
            openSimSettings(context)
        }
    }

    private const val KEY_MODE = "preferred_network_mode"
}
