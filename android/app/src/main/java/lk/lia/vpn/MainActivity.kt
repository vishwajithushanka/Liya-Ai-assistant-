package lk.lia.vpn

import android.Manifest
import android.app.NotificationChannel
import android.app.NotificationManager
import android.content.Context
import android.content.pm.PackageManager
import android.os.Build
import android.os.Bundle
import android.view.View
import android.widget.AdapterView
import android.widget.ArrayAdapter
import android.widget.EditText
import android.widget.Toast
import androidx.activity.result.contract.ActivityResultContracts
import androidx.appcompat.app.AppCompatActivity
import androidx.core.app.NotificationCompat
import androidx.core.content.ContextCompat
import androidx.lifecycle.lifecycleScope
import com.google.android.material.dialog.MaterialAlertDialogBuilder
import com.google.android.material.materialswitch.MaterialSwitch
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.Job
import kotlinx.coroutines.delay
import kotlinx.coroutines.isActive
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext
import lk.lia.vpn.databinding.ActivityMainBinding
import java.util.Locale

class MainActivity : AppCompatActivity() {

    private lateinit var binding: ActivityMainBinding
    private lateinit var prefs: Prefs

    private var nodes: List<VpnNode> = emptyList()
    private var connected = false
    private var connecting = false
    private var pendingConfig: String? = null
    private var pendingAction: (() -> Unit)? = null

    private var sessionStart = 0L
    private var sessionBase = 0L
    private var lastRx = 0L
    private var lastTx = 0L
    private var lastSampleAt = 0L

    private var downMbps = 0.0
    private var upMbps = 0.0

    private var ticker: Job? = null
    private var watchdog: Job? = null
    private var telephonyLoop: Job? = null

    private var hasRoot = false
    private var suppressSwitch = false
    private var lastSnapshot = TelephonySnapshot()

    private var weakTicks = 0
    private var strongTicks = 0
    private var autoLocked = false
    private var lastAutoAttempt = 0L

    private val phonePermissionLauncher =
        registerForActivityResult(ActivityResultContracts.RequestPermission()) { granted ->
            if (!granted) toast(getString(R.string.perm_phone_needed))
            renderLte(lastSnapshot)
        }

    private val notificationPermissionLauncher =
        registerForActivityResult(ActivityResultContracts.RequestPermission()) { /* optional */ }

    private val vpnPermissionLauncher =
        registerForActivityResult(ActivityResultContracts.StartActivityForResult()) { result ->
            val action = pendingAction
            pendingAction = null
            if (result.resultCode == RESULT_OK) {
                action?.invoke()
            } else {
                toast(getString(R.string.err_vpn_permission))
                render()
            }
        }

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        binding = ActivityMainBinding.inflate(layoutInflater)
        setContentView(binding.root)
        prefs = Prefs(this)

        askPermissions()
        wireUi()
        render()
        renderNodeSpinner()
        refreshNodes()

        lifecycleScope.launch {
            hasRoot = withContext(Dispatchers.IO) { LteLock.hasRoot() }
            renderLte(lastSnapshot)
        }

        connected = VpnManager.isUp()
        if (connected) {
            sessionStart = System.currentTimeMillis()
            lastSampleAt = sessionStart
            sessionBase = prefs.addUsage(0L)
            startTicker()
        }
        startTelephonyLoop()
    }

    override fun onResume() {
        super.onResume()
        if (connected != VpnManager.isUp()) {
            connected = VpnManager.isUp()
            if (connected) startTicker()
            render()
        }
    }

    override fun onDestroy() {
        ticker?.cancel()
        telephonyLoop?.cancel()
        if (prefs.restoreOnExit && prefs.lteLockActive && !isChangingConfigurations) {
            prefs.lteLockActive = false
            val mode = prefs.savedNetworkMode
            Thread { LteLock.restore(mode) }.start()
        }
        watchdog?.cancel()
        if (!isChangingConfigurations && !VpnManager.isUp()) {
            // Keep the notification only while a tunnel is actually running.
            clearNotification()
        }
        super.onDestroy()
    }

    /* ------------------------------------------------------------------ *
     * UI wiring
     * ------------------------------------------------------------------ */

    private fun wireUi() {
        binding.connectOrb.setOnClickListener {
            when {
                connecting -> toast(getString(R.string.please_wait))
                connected -> disconnect()
                else -> startConnect()
            }
        }

        binding.settingsBtn.setOnClickListener { showSettings() }
        binding.refreshNodes.setOnClickListener { refreshNodes() }

        binding.nodeSpinner.onItemSelectedListener = object : AdapterView.OnItemSelectedListener {
            override fun onItemSelected(parent: AdapterView<*>?, view: View?, position: Int, id: Long) {
                if (position in nodes.indices) prefs.nodeId = nodes[position].id
            }

            override fun onNothingSelected(parent: AdapterView<*>?) = Unit
        }

        binding.lteSwitch.setOnCheckedChangeListener { _, isChecked ->
            if (suppressSwitch) return@setOnCheckedChangeListener
            if (isChecked) confirmAndLock() else unlockLte()
        }

        binding.autoLteSwitch.isChecked = prefs.autoWeakLock
        binding.autoLteSwitch.setOnCheckedChangeListener { _, isChecked ->
            prefs.autoWeakLock = isChecked
            toast(getString(if (isChecked) R.string.auto_weak_lock else R.string.auto_weak_off))
        }

        binding.openNetworkSettings.setOnClickListener { LteLock.openSimSettings(this) }
        binding.openRadioInfo.setOnClickListener { LteLock.openRadioInfo(this) }
        binding.restoreLte.setOnClickListener {
            suppressSwitch = true
            binding.lteSwitch.isChecked = false
            suppressSwitch = false
            unlockLte()
        }
    }

    private fun askPermissions() {
        if (ContextCompat.checkSelfPermission(this, Manifest.permission.READ_PHONE_STATE)
            != PackageManager.PERMISSION_GRANTED
        ) {
            phonePermissionLauncher.launch(Manifest.permission.READ_PHONE_STATE)
        }
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU &&
            ContextCompat.checkSelfPermission(this, Manifest.permission.POST_NOTIFICATIONS)
            != PackageManager.PERMISSION_GRANTED
        ) {
            notificationPermissionLauncher.launch(Manifest.permission.POST_NOTIFICATIONS)
        }
    }

    private fun render() {
        binding.connectionState.text = when {
            connecting -> getString(R.string.connecting)
            connected -> getString(R.string.status_on)
            else -> getString(R.string.status_off)
        }
        binding.connectOrb.text = when {
            connecting -> getString(R.string.please_wait)
            connected -> getString(R.string.disconnect)
            else -> getString(R.string.connect)
        }
        val tint = when {
            connected -> R.color.ok
            connecting -> R.color.warn
            else -> R.color.accent
        }
        binding.connectOrb.backgroundTintList = ContextCompat.getColorStateList(this, tint)
        binding.connectOrb.setTextColor(
            ContextCompat.getColor(this, if (connected) R.color.white else R.color.orb_text)
        )

        binding.statusPill.text = binding.connectionState.text
        binding.statusPill.setTextColor(
            ContextCompat.getColor(this, if (connected) R.color.ok else R.color.muted)
        )

        binding.connectionSub.text = if (connected) {
            getString(R.string.sub_on, prefs.lastExitIp.ifBlank { "—" })
        } else {
            getString(R.string.sub_off)
        }

        binding.manualHint.visibility =
            if (prefs.manualConfig.isNotBlank()) View.VISIBLE else View.GONE

        val cap = prefs.dailyCapMb
        binding.capLabel.text = if (cap > 0) {
            getString(R.string.cap_label, cap)
        } else {
            getString(R.string.cap_none)
        }
    }

    private fun renderNodeSpinner() {
        val labels = nodes.map { it.label() }
        val adapter = ArrayAdapter(this, android.R.layout.simple_spinner_item, labels)
        adapter.setDropDownViewResource(android.R.layout.simple_spinner_dropdown_item)
        binding.nodeSpinner.adapter = adapter
        val index = nodes.indexOfFirst { it.id == prefs.nodeId }
        if (index >= 0) binding.nodeSpinner.setSelection(index)
        binding.nodeSpinner.isEnabled = nodes.isNotEmpty()
    }

    private fun renderLte(snapshot: TelephonySnapshot) {
        lastSnapshot = snapshot
        val net = TelephonyMonitor.networkName(snapshot.dataType)
        binding.lteNetwork.text = getString(R.string.lte_network, net, snapshot.operator.ifBlank { "—" })

        val bars = TelephonyMonitor.signalBars(snapshot.signalDbm)
        val dbmText = if (snapshot.signalDbm > -1) "${snapshot.signalDbm} dBm" else "—"
        binding.lteSignal.text = getString(R.string.lte_signal, dbmText, bars)

        binding.lteVolte.text = when {
            snapshot.voLte && snapshot.voiceOnLte -> getString(R.string.volte_ok)
            snapshot.voLte -> getString(R.string.volte_wait)
            else -> getString(R.string.volte_missing)
        }
        binding.lteVolte.setTextColor(
            ContextCompat.getColor(
                this,
                if (snapshot.voLte && snapshot.voiceOnLte) R.color.ok else R.color.warn
            )
        )

        binding.lteRootInfo.text = getString(
            if (hasRoot) R.string.lte_root_yes else R.string.lte_root_no
        )

        suppressSwitch = true
        binding.lteSwitch.isChecked = prefs.lteLockActive
        suppressSwitch = false
        binding.lteSwitch.isEnabled = hasRoot || prefs.lteLockActive
        binding.autoLteSwitch.isEnabled = hasRoot

        binding.lteWarning.visibility =
            if (prefs.lteLockActive && !snapshot.voiceOnLte) View.VISIBLE else View.GONE
    }

    private fun startTelephonyLoop() {
        telephonyLoop?.cancel()
        telephonyLoop = lifecycleScope.launch {
            while (isActive) {
                val snapshot = withContext(Dispatchers.IO) {
                    TelephonyMonitor.snapshot(applicationContext)
                }
                renderLte(snapshot)
                maybeAutoLock(snapshot)
                delay(2500)
            }
        }
    }

    /* ------------------------------------------------------------------ *
     * VPN
     * ------------------------------------------------------------------ */

    private fun api(): AgentApi = AgentApi(prefs.agentUrl, prefs.token, prefs.deviceId)

    private fun refreshNodes() {
        if (prefs.manualConfig.isNotBlank()) {
            binding.manualHint.visibility = View.VISIBLE
            return
        }
        lifecycleScope.launch {
            val list = withContext(Dispatchers.IO) {
                runCatching { api().nodes() }.getOrDefault(emptyList())
            }
            if (list.isNotEmpty()) {
                nodes = list
                renderNodeSpinner()
            }
        }
    }

    private fun startConnect() {
        if (connecting || connected) return

        val manual = prefs.manualConfig
        if (manual.isNotBlank()) {
            pendingConfig = manual
            requestVpnPermissionThenConnect()
            return
        }

        if (prefs.agentUrl.startsWith("http://") && !isLocalAgent(prefs.agentUrl)) {
            toast(getString(R.string.warn_plain_http))
        }

        connecting = true
        render()
        lifecycleScope.launch {
            val result = withContext(Dispatchers.IO) {
                runCatching { api().connect(prefs.nodeId, prefs.dataSaver) }
            }
            connecting = false
            val info = result.getOrNull()
            if (info == null) {
                render()
                toast(getString(R.string.err_agent, result.exceptionOrNull()?.message ?: "?"))
                return@launch
            }
            prefs.lastExitIp = info.exitIp
            pendingConfig = info.config
            requestVpnPermissionThenConnect()
        }
    }

    private fun requestVpnPermissionThenConnect() {
        val config = pendingConfig
        if (config.isNullOrBlank()) {
            toast(getString(R.string.err_no_config))
            return
        }
        val prepare = VpnManager.prepareIntent(this)
        if (prepare != null) {
            pendingAction = { applyTunnel(config) }
            vpnPermissionLauncher.launch(prepare)
        } else {
            applyTunnel(config)
        }
    }

    private fun applyTunnel(config: String) {
        connecting = true
        render()
        lifecycleScope.launch {
            val result = withContext(Dispatchers.IO) {
                runCatching { VpnManager.connect(applicationContext, config) }
            }
            connecting = false
            if (result.isSuccess) {
                connected = true
                sessionStart = System.currentTimeMillis()
                lastSampleAt = sessionStart
                lastRx = 0L
                lastTx = 0L
                downMbps = 0.0
                upMbps = 0.0
                sessionBase = prefs.addUsage(0L)
                startTicker()
                notifyStatus()
                toast(getString(R.string.connected))
            } else {
                toast(getString(R.string.err_vpn, result.exceptionOrNull()?.message ?: "?"))
            }
            render()
        }
    }

    private fun disconnect() {
        ticker?.cancel()
        lifecycleScope.launch {
            withContext(Dispatchers.IO) {
                VpnManager.disconnect(applicationContext)
                if (prefs.manualConfig.isBlank()) {
                    runCatching { api().disconnect() }
                }
            }
            connected = false
            downMbps = 0.0
            upMbps = 0.0
            clearNotification()
            binding.downValue.text = "0.0"
            binding.upValue.text = "0.0"
            render()
            toast(getString(R.string.disconnected))
        }
    }

    /* ------------------------------------------------------------------ *
     * Stats + data cap
     * ------------------------------------------------------------------ */

    private fun startTicker() {
        ticker?.cancel()
        ticker = lifecycleScope.launch {
            var persistCounter = 0
            while (isActive && connected) {
                val (rx, tx) = VpnManager.stats(applicationContext)
                val now = System.currentTimeMillis()
                val dt = (now - lastSampleAt).coerceAtLeast(200L) / 1000.0

                downMbps = ((rx - lastRx).coerceAtLeast(0L) * 8.0) / dt / 1_000_000
                upMbps = ((tx - lastTx).coerceAtLeast(0L) * 8.0) / dt / 1_000_000
                lastRx = rx
                lastTx = tx
                lastSampleAt = now

                val sessionBytes = rx + tx
                val todayBytes = sessionBase + sessionBytes
                persistCounter++
                if (persistCounter % 5 == 0) prefs.todayBytes = todayBytes

                binding.downValue.text = String.format(Locale.US, "%.1f", downMbps)
                binding.upValue.text = String.format(Locale.US, "%.1f", upMbps)
                binding.sessionValue.text = getString(R.string.this_session_value, formatBytes(sessionBytes))
                binding.todayValue.text = formatBytes(todayBytes)
                binding.sessionTime.text = formatDuration(now - sessionStart)

                val capBytes = prefs.dailyCapMb.toLong() * 1024L * 1024L
                if (capBytes > 0) {
                    val pct = (todayBytes * 100 / capBytes).coerceIn(0L, 100L).toInt()
                    binding.dataBar.progress = pct
                    binding.capLabel.text = getString(
                        R.string.cap_label_pct, pct, prefs.dailyCapMb
                    )
                    if (todayBytes >= capBytes) {
                        toast(getString(R.string.cap_reached))
                        disconnect()
                        break
                    }
                } else {
                    binding.dataBar.progress = 0
                }
                delay(1000)
            }
        }
    }

    private fun isLocalAgent(url: String): Boolean {
        val host = try {
            java.net.URI(url).host ?: ""
        } catch (e: Exception) {
            ""
        }
        val secondOctet = host.split(".").getOrNull(1)?.toIntOrNull()
        val isPrivate172 = host.startsWith("172.") && secondOctet != null && secondOctet in 16..31
        return host == "localhost" || host == "127.0.0.1" || host == "10.0.2.2" ||
                host.startsWith("192.168.") || host.startsWith("10.") || isPrivate172
    }

    private fun formatBytes(bytes: Long): String {
        if (bytes <= 0L) return "0 MB"
        val mb = bytes / 1048576.0
        return when {
            mb < 1 -> String.format(Locale.US, "%.0f KB", bytes / 1024.0)
            mb < 10 -> String.format(Locale.US, "%.2f MB", mb)
            mb < 100 -> String.format(Locale.US, "%.1f MB", mb)
            mb < 1024 -> String.format(Locale.US, "%.0f MB", mb)
            else -> String.format(Locale.US, "%.2f GB", mb / 1024.0)
        }
    }

    private fun formatDuration(millis: Long): String {
        val total = (millis / 1000).coerceAtLeast(0)
        val h = total / 3600
        val m = (total % 3600) / 60
        val s = total % 60
        return String.format(Locale.US, "%02d:%02d:%02d", h, m, s)
    }

    /* ------------------------------------------------------------------ *
     * 4G lock
     * ------------------------------------------------------------------ */

    private fun confirmAndLock() {
        if (!hasRoot) {
            suppressSwitch = true
            binding.lteSwitch.isChecked = false
            suppressSwitch = false
            showRootlessDialog()
            return
        }
        val snapshot = lastSnapshot
        if (snapshot.voLte && snapshot.voiceOnLte) {
            applyLock()
        } else {
            MaterialAlertDialogBuilder(this)
                .setTitle(R.string.lte_risk_title)
                .setMessage(R.string.lte_risk_body)
                .setPositiveButton(R.string.lte_risk_go) { _, _ -> applyLock() }
                .setNegativeButton(android.R.string.cancel) { _, _ ->
                    suppressSwitch = true
                    binding.lteSwitch.isChecked = false
                    suppressSwitch = false
                }
                .show()
        }
    }

    private fun applyLock() {
        lifecycleScope.launch {
            val before = withContext(Dispatchers.IO) { LteLock.currentMode(applicationContext) }
            val ok = withContext(Dispatchers.IO) { LteLock.lockLte() }
            prefs.savedNetworkMode = before
            prefs.lteLockActive = ok
            suppressSwitch = true
            binding.lteSwitch.isChecked = ok
            suppressSwitch = false
            toast(getString(if (ok) R.string.lte_locked else R.string.lte_failed))
            if (ok) startWatchdog()
            renderLte(lastSnapshot)
        }
    }

    private fun unlockLte() {
        lifecycleScope.launch {
            watchdog?.cancel()
            val ok = withContext(Dispatchers.IO) { LteLock.restore(prefs.savedNetworkMode) }
            prefs.lteLockActive = false
            suppressSwitch = true
            binding.lteSwitch.isChecked = false
            suppressSwitch = false
            toast(getString(if (ok) R.string.lte_restored else R.string.lte_failed))
            renderLte(lastSnapshot)
        }
    }

    /**
     * Safety net: while locked, poll the radio. If voice registration is lost for
     * two checks (and we are not in a call), put the previous mode back so calls
     * can fall back to 3G/2G again.
     */
    private fun startWatchdog() {
        watchdog?.cancel()
        watchdog = lifecycleScope.launch {
            var misses = 0
            while (isActive) {
                delay(12_000)
                if (!prefs.lteLockActive) break
                val snapshot = withContext(Dispatchers.IO) {
                    TelephonyMonitor.snapshot(applicationContext)
                }
                if (snapshot.inCall) {
                    misses = 0
                    continue
                }
                if (snapshot.simReady && !snapshot.voiceOnLte) misses++ else misses = 0
                if (misses >= 2) {
                    withContext(Dispatchers.IO) { LteLock.restore(prefs.savedNetworkMode) }
                    prefs.lteLockActive = false
                    suppressSwitch = true
                    binding.lteSwitch.isChecked = false
                    suppressSwitch = false
                    toast(getString(R.string.lte_auto_restored))
                    renderLte(snapshot)
                    break
                }
            }
        }
    }

    /**
     * Optional convenience: hold LTE while the signal is genuinely weak
     * (below -105 dBm), then release it once the signal recovers. Only runs when
     * the user enabled it, root is available and VoLTE looks healthy.
     */
    private fun maybeAutoLock(snapshot: TelephonySnapshot) {
        if (!prefs.autoWeakLock || !hasRoot) return
        if (snapshot.inCall || connecting) return
        val now = System.currentTimeMillis()

        if (!prefs.lteLockActive) {
            if (snapshot.voLte && snapshot.signalDbm in -120..-105) weakTicks++ else weakTicks = 0
            if (weakTicks >= 3 && now - lastAutoAttempt > 60_000L) {
                weakTicks = 0
                lastAutoAttempt = now
                autoLocked = true
                toast(getString(R.string.lte_auto_locked))
                applyLock()
            }
        } else if (autoLocked) {
            if (snapshot.signalDbm >= -95) strongTicks++ else strongTicks = 0
            if (strongTicks >= 6) {
                strongTicks = 0
                autoLocked = false
                lastAutoAttempt = System.currentTimeMillis()
                toast(getString(R.string.lte_auto_unlocked))
                unlockLte()
            }
        }
    }

    private fun showRootlessDialog() {
        MaterialAlertDialogBuilder(this)
            .setTitle(R.string.lte_rootless_title)
            .setMessage(R.string.lte_rootless_body)
            .setPositiveButton(R.string.open_network_settings) { _, _ ->
                LteLock.openSimSettings(this)
            }
            .setNeutralButton(R.string.radio_info) { _, _ ->
                LteLock.openRadioInfo(this)
            }
            .setNegativeButton(android.R.string.cancel, null)
            .show()
    }

    /* ------------------------------------------------------------------ *
     * Settings + notifications
     * ------------------------------------------------------------------ */

    private fun showSettings() {
        val view = layoutInflater.inflate(R.layout.dialog_settings, null)
        val urlInput = view.findViewById<EditText>(R.id.agentUrlInput)
        val tokenInput = view.findViewById<EditText>(R.id.tokenInput)
        val capInput = view.findViewById<EditText>(R.id.capInput)
        val manualInput = view.findViewById<EditText>(R.id.manualConfigInput)
        val saverSwitch = view.findViewById<MaterialSwitch>(R.id.saverSwitch)

        urlInput.setText(prefs.agentUrl)
        tokenInput.setText(prefs.token)
        capInput.setText(if (prefs.dailyCapMb > 0) prefs.dailyCapMb.toString() else "")
        manualInput.setText(prefs.manualConfig)
        saverSwitch.isChecked = prefs.dataSaver

        MaterialAlertDialogBuilder(this)
            .setTitle(R.string.settings)
            .setView(view)
            .setPositiveButton(R.string.save) { _, _ ->
                prefs.agentUrl = urlInput.text.toString()
                prefs.token = tokenInput.text.toString()
                prefs.dailyCapMb = capInput.text.toString().toIntOrNull() ?: 0
                prefs.manualConfig = manualInput.text.toString()
                prefs.dataSaver = saverSwitch.isChecked
                render()
                refreshNodes()
            }
            .setNeutralButton(R.string.test_agent) { _, _ ->
                val probe = AgentApi(
                    urlInput.text.toString(),
                    tokenInput.text.toString(),
                    prefs.deviceId
                )
                lifecycleScope.launch {
                    val ok = withContext(Dispatchers.IO) { probe.health() }
                    toast(getString(if (ok) R.string.agent_ok else R.string.agent_bad))
                }
            }
            .setNegativeButton(android.R.string.cancel, null)
            .show()
    }

    private fun notifyStatus() {
        val manager = getSystemService(NotificationManager::class.java) ?: return
        try {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                manager.createNotificationChannel(
                    NotificationChannel(
                        CHANNEL_ID,
                        getString(R.string.notif_channel),
                        NotificationManager.IMPORTANCE_LOW
                    )
                )
            }
            val notification = NotificationCompat.Builder(this, CHANNEL_ID)
                .setSmallIcon(R.drawable.ic_stat_shield)
                .setContentTitle(getString(R.string.status_on))
                .setContentText(getString(R.string.notif_text, prefs.lastExitIp.ifBlank { "—" }))
                .setOngoing(true)
                .setPriority(NotificationCompat.PRIORITY_LOW)
                .build()
            manager.notify(NOTIF_ID, notification)
        } catch (e: Exception) {
            // Notification permission missing or channel disabled — not fatal.
        }
    }

    private fun clearNotification() {
        val manager = getSystemService(Context.NOTIFICATION_SERVICE) as? NotificationManager
        manager?.cancel(NOTIF_ID)
    }

    private fun toast(message: String) {
        Toast.makeText(this, message, Toast.LENGTH_SHORT).show()
    }

    private companion object {
        const val CHANNEL_ID = "lia_vpn"
        const val NOTIF_ID = 42
    }
}
