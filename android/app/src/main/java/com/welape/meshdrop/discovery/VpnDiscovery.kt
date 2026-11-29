package com.welape.meshdrop.discovery

import android.util.Log
import com.welape.meshdrop.data.Device
import com.welape.meshdrop.data.DeviceOS
import com.welape.meshdrop.data.Identity
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.Job
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.cancelChildren
import kotlinx.coroutines.delay
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.isActive
import kotlinx.coroutines.launch
import kotlinx.serialization.Serializable
import kotlinx.serialization.encodeToString
import kotlinx.serialization.json.Json
import java.net.DatagramPacket
import java.net.DatagramSocket
import java.net.Inet4Address
import java.net.InetAddress
import java.net.InetSocketAddress
import java.net.NetworkInterface
import java.util.concurrent.ConcurrentHashMap

private const val TAG = "VpnDiscovery"

/**
 * Cross-platform UDP unicast discovery responder & prober on port 9581.
 *
 * Bridges VPN / overlay tunnels (`tun*`, `wg*`, `tailscale*`, `zt*`, `ppp*`, `utun*`,
 * CGNAT `100.64.0.0/10`) and explicit Direct IP peers where multicast mDNS does not traverse.
 */
class VpnDiscovery(
    private val identity: Identity,
    private val displayName: String,
    private val model: String?,
) {
    private val scope = CoroutineScope(SupervisorJob() + Dispatchers.IO)

    private val _devices = MutableStateFlow<List<Device>>(emptyList())
    val devices: StateFlow<List<Device>> = _devices.asStateFlow()

    private val _vpnAddresses = MutableStateFlow<List<String>>(emptyList())
    val vpnAddresses: StateFlow<List<String>> = _vpnAddresses.asStateFlow()

    private data class TimedDevice(val device: Device, val lastSeenMs: Long)

    private val discoveredMap = ConcurrentHashMap<String, TimedDevice>()
    private val lastReverseProbeMs = ConcurrentHashMap<String, Long>()

    @Volatile private var socket: DatagramSocket? = null
    @Volatile private var listenTcpPort: Int = 0
    private var receiveJob: Job? = null
    private var periodicJob: Job? = null
    private var activeProbeJob: Job? = null

    fun start(tcpPort: Int, savedPeersProvider: () -> List<String>) {
        stop()
        listenTcpPort = tcpPort
        refreshVpnInterfaces()

        val boundSocket = bindDiscoverySocket()
        socket = boundSocket

        if (boundSocket != null) {
            receiveJob = scope.launch { receiveLoop(boundSocket) }
        }

        periodicJob = scope.launch {
            while (isActive) {
                probeAll(savedPeersProvider())
                delay(REFRESH_INTERVAL_MS)
                pruneStalePeers()
            }
        }
    }

    fun probeNow(savedPeers: List<String>) {
        activeProbeJob?.cancel()
        activeProbeJob = scope.launch {
            refreshVpnInterfaces()
            probeAll(savedPeers)
            pruneStalePeers()
        }
    }

    fun stop() {
        scope.coroutineContext.cancelChildren()
        receiveJob = null
        periodicJob = null
        activeProbeJob = null
        runCatching { socket?.close() }
        socket = null
        discoveredMap.clear()
        lastReverseProbeMs.clear()
        _devices.value = emptyList()
    }

    fun refreshVpnInterfaces(): List<String> {
        val detected = detectActiveVpnIpv4Addresses()
        _vpnAddresses.value = detected
        return detected
    }

    private fun bindDiscoverySocket(): DatagramSocket? {
        return try {
            DatagramSocket(null).apply {
                reuseAddress = true
                bind(InetSocketAddress(DEFAULT_UDP_PORT))
            }.also {
                Log.i(TAG, "UDP responder bound on port $DEFAULT_UDP_PORT")
            }
        } catch (e: Exception) {
            Log.w(TAG, "UDP port $DEFAULT_UDP_PORT busy (${e.message}), falling back to ephemeral prober socket")
            runCatching { DatagramSocket(0) }.getOrNull()
        }
    }

    private suspend fun receiveLoop(sock: DatagramSocket) {
        val buf = ByteArray(2048)
        while (!sock.isClosed) {
            val packet = DatagramPacket(buf, buf.size)
            try {
                sock.receive(packet)
            } catch (_: Exception) {
                if (sock.isClosed) break
                continue
            }
            val senderAddr = packet.address ?: continue
            val senderPort = packet.port
            if (senderPort !in 1..65535) continue
            val text = runCatching {
                String(packet.data, packet.offset, packet.length, Charsets.UTF_8)
            }.getOrNull() ?: continue

            when {
                text.startsWith(PROBE_MAGIC) -> {
                    val port = listenTcpPort
                    if (port in 1..65535) {
                        val replyBytes = encodeReplyBytes(
                            identity = identity,
                            displayName = displayName,
                            model = model,
                            listenPort = port,
                        )
                        runCatching {
                            sock.send(DatagramPacket(replyBytes, replyBytes.size, senderAddr, senderPort))
                        }
                    }
                    // Symmetric discovery: if a remote peer probed us over VPN/unicast, gently probe back
                    // on 9581 (throttled per host) so both sides see each other immediately.
                    val hostStr = cleanHostAddress(senderAddr.hostAddress)
                    if (hostStr != null && !senderAddr.isLoopbackAddress) {
                        val now = System.currentTimeMillis()
                        val prev = lastReverseProbeMs[hostStr] ?: 0L
                        if (now - prev > 10_000L) {
                            lastReverseProbeMs[hostStr] = now
                            sendProbePacket(sock, senderAddr, DEFAULT_UDP_PORT)
                        }
                    }
                }
                text.startsWith("{") || text.startsWith(REPLY_MAGIC) -> {
                    val hostStr = cleanHostAddress(senderAddr.hostAddress) ?: continue
                    val device = decodeReplyToDevice(
                        raw = text,
                        senderHost = hostStr,
                        selfId = identity.id,
                        selfFp = identity.fingerprint,
                    ) ?: continue
                    discoveredMap[device.fingerprint.lowercase()] = TimedDevice(device, System.currentTimeMillis())
                    publishDevices()
                }
            }
        }
    }

    private suspend fun probeAll(savedPeers: List<String>) {
        val sock = socket ?: return
        if (sock.isClosed) return

        val vpnIps = refreshVpnInterfaces()
        val selfSet = vpnIps.toSet()

        // 1) Probe user-saved Direct IP / VPN endpoints first for instant response
        for (raw in savedPeers) {
            val (host, port) = parsePeerEndpoint(raw) ?: continue
            val addr = runCatching { InetAddress.getByName(host) }.getOrNull() ?: continue
            sendProbePacket(sock, addr, port)
            if (port != DEFAULT_UDP_PORT) {
                sendProbePacket(sock, addr, DEFAULT_UDP_PORT)
            }
        }

        // 2) Probe /24 subnets of active private / CGNAT VPN interfaces (capped to 3 interfaces)
        for (vpnIp in vpnIps.take(3)) {
            val parts = vpnIp.split('.')
            if (parts.size != 4) continue
            val b0 = parts[0].toIntOrNull() ?: continue
            val b1 = parts[1].toIntOrNull() ?: continue
            val b2 = parts[2].toIntOrNull() ?: continue
            val selfHost = parts[3].toIntOrNull() ?: continue
            if (!isScannableVpnIpv4(b0, b1)) continue

            val prefix = "$b0.$b1.$b2."
            var sentInBatch = 0
            for (hostOctet in 1..254) {
                if (hostOctet == selfHost) continue
                val candidateIp = "$prefix$hostOctet"
                if (candidateIp in selfSet) continue
                val addr = InetAddress.getByAddress(
                    byteArrayOf(b0.toByte(), b1.toByte(), b2.toByte(), hostOctet.toByte())
                )
                sendProbePacket(sock, addr, DEFAULT_UDP_PORT)
                sentInBatch++
                if (sentInBatch % 32 == 0) {
                    delay(3)
                }
            }
        }
    }

    private fun sendProbePacket(sock: DatagramSocket, address: InetAddress, port: Int) {
        if (sock.isClosed || port !in 1..65535) return
        val bytes = PROBE_BYTES
        runCatching {
            sock.send(DatagramPacket(bytes, bytes.size, address, port))
        }
    }

    private fun pruneStalePeers() {
        val now = System.currentTimeMillis()
        val removed = discoveredMap.entries.removeIf { (_, timed) ->
            now - timed.lastSeenMs > PEER_STALE_MS
        }
        if (removed) publishDevices()
    }

    private fun publishDevices() {
        _devices.value = discoveredMap.values
            .map { it.device }
            .sortedBy { it.name.lowercase() }
    }

    @Serializable
    internal data class VpnDiscoveryPayload(
        val m: String = REPLY_MAGIC,
        val v: Int = 1,
        val id: String,
        val name: String,
        val os: String = "android",
        val model: String? = null,
        val fp: String,
        val port: Int,
    )

    companion object {
        const val DEFAULT_UDP_PORT = 9581
        const val PROBE_MAGIC = "MDSD1?"
        const val REPLY_MAGIC = "MDSD1!"
        private const val REFRESH_INTERVAL_MS = 20_000L
        private const val PEER_STALE_MS = 65_000L
        private val PROBE_BYTES = PROBE_MAGIC.toByteArray(Charsets.UTF_8)

        private val wireJson = Json {
            encodeDefaults = true
            explicitNulls = false
            ignoreUnknownKeys = true
        }

        private val TUNNEL_PREFIXES = listOf(
            "tun", "wg", "tailscale", "zt", "ppp", "utun", "tap", "zerotier", "nebula",
        )

        internal fun encodeReplyBytes(
            identity: Identity,
            displayName: String,
            model: String?,
            listenPort: Int,
            os: String = DeviceOS.current.raw,
        ): ByteArray {
            val payload = VpnDiscoveryPayload(
                m = REPLY_MAGIC,
                v = 1,
                id = identity.id,
                name = displayName,
                os = os,
                model = model,
                fp = identity.fingerprint,
                port = listenPort,
            )
            return wireJson.encodeToString(payload).toByteArray(Charsets.UTF_8)
        }

        internal fun decodeReplyToDevice(
            raw: String,
            senderHost: String,
            selfId: String,
            selfFp: String,
        ): Device? {
            val jsonStart = raw.indexOf('{')
            if (jsonStart < 0) return null
            val jsonSlice = raw.substring(jsonStart).trim()
            val payload = runCatching {
                wireJson.decodeFromString<VpnDiscoveryPayload>(jsonSlice)
            }.getOrNull() ?: return null

            if (payload.m != REPLY_MAGIC) return null
            if (payload.id.length != 32 || payload.fp.length != 32) return null
            if (payload.id.equals(selfId, ignoreCase = true)) return null
            if (payload.fp.equals(selfFp, ignoreCase = true)) return null
            if (payload.port !in 1..65535) return null

            return Device(
                id = payload.id.lowercase(),
                name = payload.name,
                os = parseOs(payload.os),
                model = payload.model,
                fingerprint = payload.fp.lowercase(),
                port = payload.port,
                protocolVersion = payload.v,
                host = senderHost,
                isVpn = true,
            )
        }

        internal fun parseOs(raw: String): DeviceOS = when (raw.trim().lowercase()) {
            "ios", "ipados", "tvos", "visionos", "watchos" -> DeviceOS.IOS
            "macos", "mac", "darwin" -> DeviceOS.MACOS
            "android", "wearos" -> DeviceOS.ANDROID
            "windows", "win", "win32" -> DeviceOS.WINDOWS
            "linux" -> DeviceOS.LINUX
            else -> DeviceOS.parse(raw.trim().lowercase()) ?: DeviceOS.LINUX
        }

        internal fun isVpnInterfaceOrAddress(ifName: String, ipv4Bytes: ByteArray): Boolean {
            if (ipv4Bytes.size != 4) return false
            val b0 = ipv4Bytes[0].toInt() and 0xFF
            val b1 = ipv4Bytes[1].toInt() and 0xFF
            // Exclude RFC 2544 benchmark / Clash fake-ip 198.18.0.0/15
            if (b0 == 198 && (b1 == 18 || b1 == 19)) return false
            // Loopback / link-local / multicast guard
            if (b0 == 127 || (b0 == 169 && b1 == 254) || b0 >= 224) return false

            val lowerName = ifName.lowercase()
            if (TUNNEL_PREFIXES.any { lowerName.startsWith(it) }) return true

            // CGNAT / Tailscale 100.64.0.0/10
            if (b0 == 100 && b1 in 64..127) return true

            return false
        }

        internal fun isScannableVpnIpv4(b0: Int, b1: Int): Boolean {
            if (b0 == 198 && (b1 == 18 || b1 == 19)) return false
            return when {
                b0 == 10 -> true
                b0 == 172 && b1 in 16..31 -> true
                b0 == 192 && b1 == 168 -> true
                b0 == 100 && b1 in 64..127 -> true
                else -> false
            }
        }

        internal fun parsePeerEndpoint(raw: String): Pair<String, Int>? {
            var cleaned = raw.trim()
                .removePrefix("udp://")
                .removePrefix("tcp://")
                .removePrefix("http://")
                .removePrefix("https://")
                .trimEnd('/')
            if (cleaned.isBlank()) return null

            if (cleaned.startsWith("[")) {
                val closeIdx = cleaned.indexOf(']')
                if (closeIdx <= 1) return null
                val host = cleaned.substring(1, closeIdx)
                val rest = cleaned.substring(closeIdx + 1)
                val port = if (rest.startsWith(":")) {
                    rest.substring(1).toIntOrNull()?.takeIf { it in 1..65535 } ?: return null
                } else DEFAULT_UDP_PORT
                return host to port
            }

            val colonCount = cleaned.count { it == ':' }
            if (colonCount == 1) {
                val host = cleaned.substringBefore(':').trim()
                val port = cleaned.substringAfter(':').trim().toIntOrNull()
                if (host.isBlank() || port == null || port !in 1..65535) return null
                return host to port
            }
            if (colonCount > 1) {
                // Bare IPv6 literal without port
                return cleaned to DEFAULT_UDP_PORT
            }
            cleaned = cleaned.trim()
            return if (cleaned.isNotEmpty() && !cleaned.any { it.isWhitespace() }) {
                cleaned to DEFAULT_UDP_PORT
            } else null
        }

        internal fun normalizePeerEndpoint(raw: String): String? {
            val (host, port) = parsePeerEndpoint(raw) ?: return null
            return if (port == DEFAULT_UDP_PORT) {
                host
            } else if (host.contains(':')) {
                "[$host]:$port"
            } else {
                "$host:$port"
            }
        }

        fun isMainlandChinaRegion(): Boolean =
            java.util.Locale.getDefault().country.equals("CN", ignoreCase = true)

        fun detectActiveVpnIpv4Addresses(): List<String> {
            if (isMainlandChinaRegion()) return emptyList()
            val out = LinkedHashSet<String>()
            val interfaces = runCatching { NetworkInterface.getNetworkInterfaces() }.getOrNull() ?: return emptyList()
            while (interfaces.hasMoreElements()) {
                val nif = runCatching { interfaces.nextElement() }.getOrNull() ?: continue
                val up = runCatching { nif.isUp && !nif.isLoopback }.getOrDefault(false)
                if (!up) continue
                val name = nif.name ?: continue
                val addrs = nif.inetAddresses
                while (addrs.hasMoreElements()) {
                    val addr = addrs.nextElement()
                    if (addr is Inet4Address && !addr.isLoopbackAddress && !addr.isLinkLocalAddress && !addr.isMulticastAddress) {
                        if (isVpnInterfaceOrAddress(name, addr.address)) {
                            addr.hostAddress?.let { out.add(it) }
                        }
                    }
                }
            }
            return out.toList()
        }

        private fun cleanHostAddress(raw: String?): String? {
            if (raw.isNullOrBlank()) return null
            return raw.substringBefore('%').trim().takeIf { it.isNotEmpty() }
        }
    }
}
