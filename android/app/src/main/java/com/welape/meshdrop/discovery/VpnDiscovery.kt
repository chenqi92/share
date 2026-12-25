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
    private val learnedPeersMs = ConcurrentHashMap<String, Long>()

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

    fun evictRemovedPeer(removedEntry: String, remainingPeers: List<String>) {
        val changed = discoveredMap.entries.removeIf { (_, timed) ->
            val host = timed.device.host ?: return@removeIf false
            entryMatchesHost(removedEntry, host) && remainingPeers.none { entryMatchesHost(it, host) }
        }
        if (changed) publishDevices()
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
        learnedPeersMs.clear()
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
                    // on 9581 (throttled per host) and remember it so both sides see each other immediately.
                    val hostStr = cleanHostAddress(senderAddr.hostAddress)
                    if (hostStr != null && !senderAddr.isLinkLocalAddress) {
                        val now = System.currentTimeMillis()
                        if (!senderAddr.isLoopbackAddress) {
                            recordLearnedPeer(hostStr, now)
                        }
                        val throttleKey = if (senderAddr.isLoopbackAddress) "$hostStr:$senderPort" else hostStr
                        val prev = lastReverseProbeMs[throttleKey] ?: 0L
                        if (now - prev >= REVERSE_PROBE_COOLDOWN_MS) {
                            lastReverseProbeMs[throttleKey] = now
                            if (!senderAddr.isLoopbackAddress) {
                                sendProbePacket(sock, senderAddr, DEFAULT_UDP_PORT)
                            }
                            if (senderPort != DEFAULT_UDP_PORT) {
                                sendProbePacket(sock, senderAddr, senderPort)
                            }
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
        val selfSet = (vpnIps + detectAllLocalIpv4Addresses()).toSet()
        val probedDefaultPort = HashSet<String>()
        var sentInBatch = 0

        // 1) Probe user-saved Direct IP / VPN endpoints & cross-subnet CIDRs/ranges first
        for (raw in savedPeers) {
            val expanded = expandPeerIpv4Literals(raw)
            if (expanded != null) {
                for (ip in expanded) {
                    if (ip in selfSet || !probedDefaultPort.add(ip)) continue
                    val octets = parseIpv4Octets(ip) ?: continue
                    val addr = InetAddress.getByAddress(
                        byteArrayOf(octets[0].toByte(), octets[1].toByte(), octets[2].toByte(), octets[3].toByte())
                    )
                    sendProbePacket(sock, addr, DEFAULT_UDP_PORT)
                    sentInBatch++
                    if (sentInBatch % 32 == 0) {
                        delay(3)
                    }
                }
            } else {
                val (host, port) = parsePeerEndpoint(raw) ?: continue
                val addr = runCatching { InetAddress.getByName(host) }.getOrNull() ?: continue
                val hostIp = cleanHostAddress(addr.hostAddress)
                if (port == DEFAULT_UDP_PORT && hostIp != null) {
                    if (hostIp !in selfSet && probedDefaultPort.add(hostIp)) {
                        sendProbePacket(sock, addr, DEFAULT_UDP_PORT)
                    }
                } else {
                    sendProbePacket(sock, addr, port)
                    if (port != DEFAULT_UDP_PORT) {
                        if (hostIp == null || (hostIp !in selfSet && probedDefaultPort.add(hostIp))) {
                            sendProbePacket(sock, addr, DEFAULT_UDP_PORT)
                        }
                    }
                }
            }
        }

        // 1b) Probe inbound-learned cross-subnet peer IPs
        for (learnedIp in learnedPeersMs.keys) {
            if (learnedIp in selfSet || !probedDefaultPort.add(learnedIp)) continue
            val octets = parseIpv4Octets(learnedIp) ?: continue
            val addr = InetAddress.getByAddress(
                byteArrayOf(octets[0].toByte(), octets[1].toByte(), octets[2].toByte(), octets[3].toByte())
            )
            sendProbePacket(sock, addr, DEFAULT_UDP_PORT)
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
            for (hostOctet in 1..254) {
                if (hostOctet == selfHost) continue
                val candidateIp = "$prefix$hostOctet"
                if (candidateIp in selfSet || !probedDefaultPort.add(candidateIp)) continue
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

    private fun recordLearnedPeer(ip: String, nowMs: Long) {
        learnedPeersMs[ip] = nowMs
        if (learnedPeersMs.size > MAX_LEARNED_PEERS) {
            val oldest = learnedPeersMs.entries.minByOrNull { it.value }?.key
            if (oldest != null) learnedPeersMs.remove(oldest)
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
        learnedPeersMs.entries.removeIf { (_, ts) -> now - ts > LEARNED_PEER_TTL_MS }
        lastReverseProbeMs.entries.removeIf { (_, ts) -> now - ts > LEARNED_PEER_TTL_MS }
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
        const val MIN_SUBNET_PREFIX_LEN = 22
        private const val REFRESH_INTERVAL_MS = 20_000L
        private const val PEER_STALE_MS = 65_000L
        private const val LEARNED_PEER_TTL_MS = 300_000L
        private const val REVERSE_PROBE_COOLDOWN_MS = 10_000L
        private const val MAX_LEARNED_PEERS = 64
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

        internal fun parseIpv4Octets(ip: String): IntArray? {
            val parts = ip.split('.')
            if (parts.size != 4) return null
            val out = IntArray(4)
            for (i in 0..3) {
                val v = parts[i].toIntOrNull() ?: return null
                if (v !in 0..255) return null
                out[i] = v
            }
            return out
        }

        private fun ipv4ToU32(octets: IntArray): Long =
            ((octets[0].toLong() and 0xFF) shl 24) or
                ((octets[1].toLong() and 0xFF) shl 16) or
                ((octets[2].toLong() and 0xFF) shl 8) or
                (octets[3].toLong() and 0xFF)

        private fun u32ToIpv4(v: Long): String =
            "${(v ushr 24) and 0xFF}.${(v ushr 16) and 0xFF}.${(v ushr 8) and 0xFF}.${v and 0xFF}"

        internal fun parsePeerEndpoint(raw: String): Pair<String, Int>? {
            var cleaned = raw.trim()
            for (scheme in listOf("meshdrop://", "udp://", "tcp://", "http://", "https://")) {
                if (cleaned.startsWith(scheme, ignoreCase = true)) {
                    cleaned = cleaned.substring(scheme.length)
                    break
                }
            }
            cleaned = cleaned.substringBefore('/').trim()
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
            var trimmed = raw.trim()
            if (trimmed.isEmpty()) return null
            var hadScheme = false
            for (scheme in listOf("meshdrop://", "udp://", "tcp://", "http://", "https://")) {
                if (trimmed.startsWith(scheme, ignoreCase = true)) {
                    trimmed = trimmed.substring(scheme.length)
                    hadScheme = true
                    break
                }
            }
            trimmed = trimmed.trim()
            if (trimmed.isEmpty() || trimmed.any { it.isWhitespace() || it.isISOControl() }) return null

            // 1. CIDR private/CGNAT subnet (e.g. 192.168.50.0/24, /22..32)
            if (!hadScheme && '/' in trimmed) {
                val ipPart = trimmed.substringBefore('/').trim()
                val prefixPart = trimmed.substringAfter('/').trim()
                val octets = parseIpv4Octets(ipPart)
                if (octets != null) {
                    val prefixLen = prefixPart.toIntOrNull() ?: return null
                    if (prefixLen !in MIN_SUBNET_PREFIX_LEN..32 || !isScannableVpnIpv4(octets[0], octets[1])) {
                        return null
                    }
                    if (prefixLen == 32) return ipPart
                    val mask = (0xFFFF_FFFFL shl (32 - prefixLen)) and 0xFFFF_FFFFL
                    val net = ipv4ToU32(octets) and mask
                    val netOct0 = ((net ushr 24) and 0xFF).toInt()
                    val netOct1 = ((net ushr 16) and 0xFF).toInt()
                    if (!isScannableVpnIpv4(netOct0, netOct1)) return null
                    return "${u32ToIpv4(net)}/$prefixLen"
                }
            }

            val withoutPath = trimmed.substringBefore('/').trim()
            if (withoutPath.isEmpty()) return null

            // 2. Wildcard / last-octet range / bare .0 private subnet shorthand
            if (':' !in withoutPath) {
                val parts = withoutPath.split('.')
                if (parts.size == 4) {
                    val a = parts[0].toIntOrNull()
                    val b = parts[1].toIntOrNull()
                    val c = parts[2].toIntOrNull()
                    if (a != null && b != null && c != null && a in 0..255 && b in 0..255 && c in 0..255) {
                        val last = parts[3]
                        if (last == "*") {
                            return if (isScannableVpnIpv4(a, b)) "$a.$b.$c.0/24" else null
                        }
                        if ('-' in last) {
                            val start = last.substringBefore('-').toIntOrNull() ?: return null
                            val end = last.substringAfter('-').toIntOrNull() ?: return null
                            if (!isScannableVpnIpv4(a, b) || start < 1 || end > 254 || start > end) return null
                            return when {
                                start == end -> "$a.$b.$c.$start"
                                start == 1 && end == 254 -> "$a.$b.$c.0/24"
                                else -> "$a.$b.$c.$start-$end"
                            }
                        }
                        if (last == "0" && isScannableVpnIpv4(a, b)) {
                            return "$a.$b.$c.0/24"
                        }
                    }
                }
            }

            val (host, port) = parsePeerEndpoint(raw) ?: return null
            return if (port == DEFAULT_UDP_PORT) {
                host
            } else if (host.contains(':')) {
                "[$host]:$port"
            } else {
                "$host:$port"
            }
        }

        internal fun expandPeerIpv4Literals(entry: String): List<String>? {
            val trimmed = entry.trim()
            if ('/' in trimmed) {
                val ipPart = trimmed.substringBefore('/')
                val prefixLen = trimmed.substringAfter('/').toIntOrNull() ?: return emptyList()
                val octets = parseIpv4Octets(ipPart) ?: return emptyList()
                if (prefixLen !in MIN_SUBNET_PREFIX_LEN..31 || !isScannableVpnIpv4(octets[0], octets[1])) {
                    return emptyList()
                }
                val mask = (0xFFFF_FFFFL shl (32 - prefixLen)) and 0xFFFF_FFFFL
                val net = ipv4ToU32(octets) and mask
                val bcast = net or (mask.inv() and 0xFFFF_FFFFL)
                val first = if (prefixLen == 31) net else net + 1
                val last = if (prefixLen == 31) bcast else bcast - 1
                val out = ArrayList<String>((last - first + 1).toInt())
                for (cur in first..last) out.add(u32ToIpv4(cur))
                return out
            }
            if (':' !in trimmed) {
                val parts = trimmed.split('.')
                if (parts.size == 4 && '-' in parts[3]) {
                    val a = parts[0].toIntOrNull() ?: return emptyList()
                    val b = parts[1].toIntOrNull() ?: return emptyList()
                    val c = parts[2].toIntOrNull() ?: return emptyList()
                    val start = parts[3].substringBefore('-').toIntOrNull() ?: return emptyList()
                    val end = parts[3].substringAfter('-').toIntOrNull() ?: return emptyList()
                    if (a !in 0..255 || b !in 0..255 || c !in 0..255 || !isScannableVpnIpv4(a, b) || start < 1 || end > 254 || start > end) {
                        return emptyList()
                    }
                    return (start..end).map { "$a.$b.$c.$it" }
                }
            }
            return null
        }

        internal fun entryMatchesHost(entry: String, host: String): Boolean {
            val cleanTarget = cleanHostAddress(host) ?: return false
            val trimmed = entry.trim()
            if ('/' in trimmed) {
                val netOctets = parseIpv4Octets(trimmed.substringBefore('/')) ?: return false
                val hostOctets = parseIpv4Octets(cleanTarget) ?: return false
                val prefixLen = trimmed.substringAfter('/').toIntOrNull() ?: return false
                if (prefixLen !in MIN_SUBNET_PREFIX_LEN..32) return false
                val mask = if (prefixLen == 0) 0L else ((0xFFFF_FFFFL shl (32 - prefixLen)) and 0xFFFF_FFFFL)
                return (ipv4ToU32(netOctets) and mask) == (ipv4ToU32(hostOctets) and mask)
            }
            if (':' !in trimmed) {
                val parts = trimmed.split('.')
                if (parts.size == 4 && '-' in parts[3]) {
                    val a = parts[0].toIntOrNull() ?: return false
                    val b = parts[1].toIntOrNull() ?: return false
                    val c = parts[2].toIntOrNull() ?: return false
                    val start = parts[3].substringBefore('-').toIntOrNull() ?: return false
                    val end = parts[3].substringAfter('-').toIntOrNull() ?: return false
                    val target = parseIpv4Octets(cleanTarget) ?: return false
                    return target[0] == a && target[1] == b && target[2] == c && target[3] in start..end
                }
            }
            val entryHost = parsePeerEndpoint(trimmed)?.first ?: trimmed
            return entryHost.equals(cleanTarget, ignoreCase = true)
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

        fun detectAllLocalIpv4Addresses(): List<String> {
            val out = LinkedHashSet<String>()
            val interfaces = runCatching { NetworkInterface.getNetworkInterfaces() }.getOrNull() ?: return emptyList()
            while (interfaces.hasMoreElements()) {
                val nif = runCatching { interfaces.nextElement() }.getOrNull() ?: continue
                val up = runCatching { nif.isUp && !nif.isLoopback }.getOrDefault(false)
                if (!up) continue
                val addrs = nif.inetAddresses
                while (addrs.hasMoreElements()) {
                    val addr = addrs.nextElement()
                    if (addr is Inet4Address && !addr.isLoopbackAddress && !addr.isLinkLocalAddress && !addr.isMulticastAddress) {
                        addr.hostAddress?.let { out.add(it) }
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
