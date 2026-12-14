package lk.lia.vpn

import org.json.JSONArray
import org.json.JSONObject
import java.io.BufferedReader
import java.io.InputStreamReader
import java.net.HttpURLConnection
import java.net.URL

/** One server in one country, as advertised by the Lia VPN agent. */
data class VpnNode(
    val id: String,
    val country: String,
    val city: String,
    val flag: String,
    val ping: Int,
    val load: Int
) {
    fun label(): String = "$flag $country · $city"
}

/** What the agent needs from us when starting a tunnel. */
data class ConnectInfo(
    val config: String,
    val exitIp: String,
    val country: String,
    val city: String
)

/**
 * Minimal HTTP client for the Lia VPN agent (see vpn/backend/server.js).
 * Uses HttpURLConnection so the app has no extra networking dependency.
 */
class AgentApi(
    private val baseUrl: String,
    private val token: String,
    private val deviceId: String
) {

    private fun open(path: String, method: String): HttpURLConnection {
        val base = baseUrl.trim().trimEnd('/')
        require(base.isNotEmpty()) { "agent URL is empty" }
        val conn = URL(base + path).openConnection() as HttpURLConnection
        conn.requestMethod = method
        conn.connectTimeout = 8000
        conn.readTimeout = 15000
        conn.setRequestProperty("accept", "application/json")
        conn.setRequestProperty("x-device-id", deviceId)
        if (token.isNotBlank()) conn.setRequestProperty("authorization", "Bearer $token")
        return conn
    }

    private fun readBody(conn: HttpURLConnection): String {
        val code = conn.responseCode
        val stream = if (code in 200..299) conn.inputStream else conn.errorStream
        val text = stream?.let { input ->
            BufferedReader(InputStreamReader(input)).use { it.readText() }
        } ?: ""
        if (code !in 200..299) {
            throw IllegalStateException("HTTP $code ${text.take(140)}".trim())
        }
        return text
    }

    fun health(): Boolean {
        var conn: HttpURLConnection? = null
        return try {
            conn = open("/api/health", "GET")
            conn.responseCode == 200 && readBody(conn).contains("\"ok\":true")
        } catch (e: Exception) {
            false
        } finally {
            conn?.disconnect()
        }
    }

    fun nodes(): List<VpnNode> {
        val conn = open("/api/nodes", "GET")
        return try {
            val json = JSONObject(readBody(conn))
            val arr: JSONArray = json.optJSONArray("nodes") ?: JSONArray()
            (0 until arr.length()).map { i ->
                val o = arr.getJSONObject(i)
                VpnNode(
                    id = o.optString("id"),
                    country = o.optString("country", o.optString("id")),
                    city = o.optString("city", ""),
                    flag = o.optString("flag", "🌐"),
                    ping = o.optInt("ping", 0),
                    load = o.optInt("load", 0)
                )
            }
        } finally {
            conn.disconnect()
        }
    }

    fun connect(nodeId: String, dataSaver: Boolean): ConnectInfo {
        val conn = open("/api/connect", "POST")
        return try {
            conn.doOutput = true
            conn.setRequestProperty("content-type", "application/json")
            val payload = JSONObject()
                .put("node", nodeId)
                .put("protocol", "wireguard")
                .put("dataSaver", dataSaver)
                .toString()
            conn.outputStream.use { it.write(payload.toByteArray(Charsets.UTF_8)) }

            val json = JSONObject(readBody(conn))
            if (!json.optBoolean("ok", false)) {
                throw IllegalStateException(json.optString("error", "connect failed"))
            }
            val config = json.optString("config", "")
            if (config.isBlank()) throw IllegalStateException("agent returned an empty config")
            ConnectInfo(
                config = config,
                exitIp = json.optString("exitIp", ""),
                country = json.optString("country", ""),
                city = json.optString("city", "")
            )
        } finally {
            conn.disconnect()
        }
    }

    fun disconnect() {
        try {
            val conn = open("/api/disconnect", "POST")
            conn.doOutput = true
            conn.outputStream.use { it.write("{}".toByteArray(Charsets.UTF_8)) }
            conn.responseCode // force the request to be sent
            conn.disconnect()
        } catch (e: Exception) {
            // The peer also expires by TTL on the server — safe to ignore.
        }
    }
}
