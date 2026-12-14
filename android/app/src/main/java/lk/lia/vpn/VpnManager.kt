package lk.lia.vpn

import android.content.Context
import android.content.Intent
import android.net.VpnService
import com.wireguard.android.backend.GoBackend
import com.wireguard.android.backend.Tunnel
import com.wireguard.config.Config
import java.io.BufferedReader
import java.io.StringReader
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext

/**
 * Tunnel identity. The WireGuard library only needs a name and a state callback;
 * the actual tun device is owned by GoBackend's VpnService.
 */
class LiaTunnel(private val tunnelName: String) : Tunnel {

    @Volatile
    var state: Tunnel.State = Tunnel.State.DOWN
        private set

    override fun getName(): String = tunnelName

    override fun onStateChange(newState: Tunnel.State) {
        state = newState
    }
}

/**
 * Process-wide WireGuard backend holder.
 *
 * The backend must outlive the Activity (a configuration change or rotation kills
 * Activity objects, not the process), otherwise the tunnel can no longer be shut
 * down. Keep the reference here, never in an Activity field.
 */
object VpnManager {

    private const val TUNNEL_NAME = "lia0"

    @Volatile
    private var backend: GoBackend? = null

    @Volatile
    private var tunnel: LiaTunnel? = null

    private fun backend(context: Context): GoBackend {
        var current = backend
        if (current == null) {
            synchronized(this) {
                current = backend
                if (current == null) {
                    current = GoBackend(context.applicationContext)
                    backend = current
                }
            }
        }
        return current!!
    }

    /** The system VPN consent dialog, or null when we are already prepared. */
    fun prepareIntent(context: Context): Intent? = VpnService.prepare(context)

    suspend fun connect(context: Context, wgQuickConfig: String) = withContext(Dispatchers.IO) {
        val parsed = Config.parse(BufferedReader(StringReader(wgQuickConfig)))
        val t = tunnel ?: LiaTunnel(TUNNEL_NAME).also { tunnel = it }
        backend(context).setState(t, Tunnel.State.UP, parsed)
        Unit
    }

    suspend fun disconnect(context: Context) = withContext(Dispatchers.IO) {
        val b = backend
        val t = tunnel
        if (b != null && t != null) {
            try {
                b.setState(t, Tunnel.State.DOWN, null)
            } catch (e: Exception) {
                // Nothing to tear down.
            }
        }
        Unit
    }

    fun isUp(): Boolean = tunnel?.state == Tunnel.State.UP

    /** rx/tx bytes since the tunnel came up. */
    fun stats(context: Context): Pair<Long, Long> {
        val b = backend ?: return 0L to 0L
        val t = tunnel ?: return 0L to 0L
        return try {
            val s = b.getStatistics(t)
            s.totalRx() to s.totalTx()
        } catch (e: Exception) {
            0L to 0L
        }
    }

    fun backendVersion(context: Context): String = try {
        backend(context).version ?: ""
    } catch (e: Exception) {
        ""
    }
}
