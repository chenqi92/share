package com.welape.meshdrop.transport

import android.content.Context
import android.net.Uri
import android.os.Build
import android.util.Log
import com.welape.meshdrop.R
import com.welape.meshdrop.data.ClipboardEntry
import com.welape.meshdrop.data.Device
import com.welape.meshdrop.data.DeviceOS
import com.welape.meshdrop.data.HistoryItem
import com.welape.meshdrop.data.HistoryKind
import com.welape.meshdrop.data.TransferMetrics
import com.welape.meshdrop.data.Identity
import com.welape.meshdrop.data.IdentityStore
import com.welape.meshdrop.data.PairingDecision
import com.welape.meshdrop.data.PendingFileOffer
import com.welape.meshdrop.data.PendingPairing
import com.welape.meshdrop.data.SessionThroughput
import com.welape.meshdrop.data.TransferDirection
import com.welape.meshdrop.data.TransferStatus
import com.welape.meshdrop.data.TrustRecord
import com.welape.meshdrop.data.TrustStore
import com.welape.meshdrop.discovery.MdnsDiscovery
import com.welape.meshdrop.discovery.VpnDiscovery
import com.welape.meshdrop.protocol.FileAcceptMessage
import com.welape.meshdrop.protocol.FileCancelMessage
import com.welape.meshdrop.protocol.FileChunkHeader
import com.welape.meshdrop.protocol.FileCompleteMessage
import com.welape.meshdrop.protocol.FileMeta
import com.welape.meshdrop.protocol.FileOfferMessage
import com.welape.meshdrop.protocol.FileRejectMessage
import com.welape.meshdrop.protocol.ClipboardMessage
import com.welape.meshdrop.protocol.HelloAckMessage
import com.welape.meshdrop.protocol.HelloMessage
import com.welape.meshdrop.protocol.MessageCodec
import com.welape.meshdrop.protocol.MessageType
import com.welape.meshdrop.protocol.TextMessage
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.Job
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.cancel
import kotlinx.coroutines.delay
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.flow.combine
import kotlinx.coroutines.flow.getAndUpdate
import kotlinx.coroutines.flow.update
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext
import java.io.File
import java.io.FileInputStream
import java.io.FileOutputStream
import java.io.OutputStream
import java.net.ServerSocket
import java.security.MessageDigest
import java.util.UUID
import java.util.concurrent.ConcurrentHashMap

private const val TAG = "ShareEngine"
const val DEFAULT_TCP_PORT = 9580
private const val CHUNK_SIZE = 256 * 1024

/** FILE_CHUNK data 段硬上限，见 transport.md。超出即视为违规并断连。 */
private const val MAX_CHUNK_DATA = 4 * 1024 * 1024

/** 单次 FILE_OFFER 文件数上限（transport.md：≤ 1024）。超出即关连接，防海量 index 放大。 */
private const val MAX_OFFER_FILES = 1024

/** TEXT / FILE_OFFER 去重窗口：同一 (peer_fp, message_id) 在该时间内重复出现即丢弃。 */
private const val REPLAY_WINDOW_MS = 5L * 60 * 1000

/** 接收 chunk 时每写满这么多字节就把进度刷一次 ResumeStore。4 MiB ≈ 16 个 256 KiB chunk。 */
private const val RESUME_PERSIST_INTERVAL: Long = 4L * 1024 * 1024

/**
 * 顶层引擎：单例化通过 [com.welape.meshdrop.ShareApplication.engine] 暴露。
 *
 * 完整链路：
 * - sendText / sendFile：建出方 Connection → HELLO/ACK → TEXT 或 FILE_OFFER →
 *   流式 chunk → 等 COMPLETE → 关
 * - 入方：accept → HELLO → 信任校验 / 配对 → ACK → 业务消息分发
 */
class ShareEngine(private val context: Context) {
    val identity: Identity = IdentityStore.loadOrCreate(context)
    val displayName: String = Build.MODEL ?: "Android"
    private val model: String = "${Build.MANUFACTURER} ${Build.MODEL}"

    private val trustStore = TrustStore(context)
    private val resumeStore = ResumeStore.forContext(context)
    private val historyStore = HistoryStore.forContext(context)
    private val discovery = MdnsDiscovery(context, identity, displayName, model)
    private val vpnDiscovery = VpnDiscovery(identity, displayName, model)
    private val scope = CoroutineScope(SupervisorJob() + Dispatchers.IO)

    /** 历史只在引擎首次 start 时从盘里 load 一次，避免重复 start 时把会话内已插入的条目冲掉。 */
    @Volatile private var historyLoaded = false

    private val _devices = MutableStateFlow<List<Device>>(emptyList())
    val devices: StateFlow<List<Device>> = _devices.asStateFlow()

    private val _history = MutableStateFlow<List<HistoryItem>>(emptyList())
    val history: StateFlow<List<HistoryItem>> = _history.asStateFlow()

    private val _pendingPairings = MutableStateFlow<List<PendingPairing>>(emptyList())
    val pendingPairings: StateFlow<List<PendingPairing>> = _pendingPairings.asStateFlow()

    private val _pendingFileOffers = MutableStateFlow<List<PendingFileOffer>>(emptyList())
    val pendingFileOffers: StateFlow<List<PendingFileOffer>> = _pendingFileOffers.asStateFlow()

    private val _pairingTargets = MutableStateFlow(emptySet<String>())
    val pairingTargets = _pairingTargets.asStateFlow()

    private val _trusted = MutableStateFlow<List<TrustRecord>>(emptyList())
    val trusted: StateFlow<List<TrustRecord>> = _trusted.asStateFlow()

    private val _isStarting = MutableStateFlow(false)
    val isStarting: StateFlow<Boolean> = _isStarting.asStateFlow()

    private val _lastError = MutableStateFlow<String?>(null)
    val lastError: StateFlow<String?> = _lastError.asStateFlow()

    /** 进行中传输的实时速率 + ETA。key = history.id。terminal 时被 updateHistoryStatus 移除。 */
    private val _transferMetrics = MutableStateFlow<Map<UUID, TransferMetrics>>(emptyMap())
    val transferMetrics: StateFlow<Map<UUID, TransferMetrics>> = _transferMetrics.asStateFlow()

    /** 收到的剪贴板推送（最新在前，上限 50）。见 protocol/messages.md §0x11。 */
    private val _clipboardInbox = MutableStateFlow<List<ClipboardEntry>>(emptyList())
    val clipboardInbox: StateFlow<List<ClipboardEntry>> = _clipboardInbox.asStateFlow()

    /** 会话级吞吐时间序列（每秒采样，最新在后），供传输页速度柱状图绘制真实数据。 */
    private val _sessionThroughput = MutableStateFlow(SessionThroughput())
    val sessionThroughput: StateFlow<SessionThroughput> = _sessionThroughput.asStateFlow()

    /** 每个对端未读入站文本条数（key = peer.fingerprint，与会话键统一）。收到入站文本 +1；打开会话时 markRead 清零。 */
    private val _unreadByPeer = MutableStateFlow<Map<String, Int>>(emptyMap())
    val unreadByPeer: StateFlow<Map<String, Int>> = _unreadByPeer.asStateFlow()

    /** 打开某对端会话时清掉其未读计数。 */
    fun markRead(peerId: String) {
        if (_unreadByPeer.value.containsKey(peerId)) {
            _unreadByPeer.value = _unreadByPeer.value - peerId
        }
    }

    /** 设置：收到来自已信任设备的文件 offer 时自动接受（持久化到 SharedPreferences）。 */
    private val settingsPrefs =
        context.getSharedPreferences("meshdrop_settings", Context.MODE_PRIVATE)
    private val _autoAcceptFromTrusted =
        MutableStateFlow(settingsPrefs.getBoolean("autoAcceptTrusted", true))
    val autoAcceptFromTrusted: StateFlow<Boolean> = _autoAcceptFromTrusted.asStateFlow()
    fun setAutoAcceptFromTrusted(value: Boolean) {
        _autoAcceptFromTrusted.value = value
        settingsPrefs.edit().putBoolean("autoAcceptTrusted", value).apply()
    }

    /** 活跃 VPN / 隧道接口 IPv4 地址列表（tun*, wg*, tailscale*, zt*, ppp*, utun*, 100.64.0.0/10）。 */
    val vpnAddresses: StateFlow<List<String>> = vpnDiscovery.vpnAddresses

    private val _listenPort = MutableStateFlow(0)
    val listenPort: StateFlow<Int> = _listenPort.asStateFlow()

    /** 用户手动添加的 VPN / 直连 IP 端点（持久化到 SharedPreferences "vpnPeers"）。 */
    private val _vpnPeers = MutableStateFlow(loadPersistedVpnPeers())
    val vpnPeers: StateFlow<List<String>> = _vpnPeers.asStateFlow()

    private fun loadPersistedVpnPeers(): List<String> {
        val fromSet = runCatching { settingsPrefs.getStringSet("vpnPeers", null) }.getOrNull()
        if (fromSet != null) return fromSet.mapNotNull { VpnDiscovery.normalizePeerEndpoint(it) }.distinct().sorted()
        val raw = runCatching { settingsPrefs.getString("vpnPeers", null) }.getOrNull().orEmpty()
        return raw.split(',', '\n').mapNotNull { VpnDiscovery.normalizePeerEndpoint(it) }.distinct()
    }

    private fun persistVpnPeers(peers: List<String>) {
        settingsPrefs.edit().putStringSet("vpnPeers", peers.toSet()).apply()
    }

    fun addVpnPeer(hostPort: String) {
        val normalized = VpnDiscovery.normalizePeerEndpoint(hostPort) ?: return
        val updated = (_vpnPeers.value + normalized).distinct()
        _vpnPeers.value = updated
        persistVpnPeers(updated)
        vpnDiscovery.probeNow(updated)
    }

    fun removeVpnPeer(hostPort: String) {
        val normalized = VpnDiscovery.normalizePeerEndpoint(hostPort) ?: hostPort.trim()
        val updated = _vpnPeers.value.filterNot { it.equals(normalized, ignoreCase = true) || it.equals(hostPort.trim(), ignoreCase = true) }
        _vpnPeers.value = updated
        persistVpnPeers(updated)
        vpnDiscovery.evictRemovedPeer(normalized, updated)
        vpnDiscovery.probeNow(updated)
    }

    fun refreshDiscovery() {
        vpnDiscovery.probeNow(_vpnPeers.value)
    }

    private val contexts = ConcurrentHashMap<UUID, ConnectionContext>()

    /**
     * 重放去重：key = "<peer_fp>:<message_id>"，value = 首次接收时间戳。
     * 命中且仍在 5 分钟窗口内 → 丢弃。每次记录时顺带清理过期项，避免无界增长。
     */
    private val seenMessageIds = ConcurrentHashMap<String, Long>()

    /** 返回 true 表示这是窗口内的重复消息，应丢弃。 */
    private fun isReplay(peerFingerprint: String, messageId: String): Boolean {
        val now = System.currentTimeMillis()
        // 顺手清理过期项。
        seenMessageIds.entries.removeAll { now - it.value > REPLAY_WINDOW_MS }
        val key = "$peerFingerprint:$messageId"
        val prev = seenMessageIds.putIfAbsent(key, now)
        return prev != null && now - prev <= REPLAY_WINDOW_MS
    }

    private var listener: ServerSocket? = null
    private var acceptJob: Job? = null
    private var devicesJob: Job? = null
    private var throughputJob: Job? = null

    // MARK: - 生命周期

    /**
     * 把上次进程的历史从盘里 load 进内存（最新在前）。历史是纯本地数据，与网络监听解耦：
     * App 启动即可恢复，不受 NEARBY_WIFI_DEVICES 权限是否授予影响。幂等，start() 后重复调用安全。
     */
    fun loadHistoryIfNeeded() {
        if (historyLoaded) return
        historyLoaded = true
        scope.launch {
            // 进行中态会被 normalize 成「连接中断」失败态（见 HistoryStore.toStatus）。
            val persisted = historyStore.load(context.getString(R.string.engine_conn_lost))
            if (persisted.isNotEmpty()) {
                // 会话内可能已先插入条目；保持「本会话新条目在前 + 历史快照在后」，按 id 去重。
                val liveIds = _history.value.map { it.id }.toSet()
                _history.value = _history.value + persisted.filter { it.id !in liveIds }
            }
        }
    }

    fun start() {
        if (listener != null) return
        _isStarting.value = true
        _lastError.value = null
        loadHistoryIfNeeded()
        scope.launch {
            try {
                val sock = try {
                    ServerSocket(DEFAULT_TCP_PORT)
                } catch (_: Exception) {
                    ServerSocket(0)
                }
                listener = sock
                val port = sock.localPort
                _listenPort.value = port
                Log.i(TAG, "listening on port $port")

                runCatching { discovery.start(port) }.onFailure { Log.w(TAG, "mDNS start failed", it) }
                vpnDiscovery.start(port) { _vpnPeers.value }
                devicesJob = launch {
                    combine(discovery.devices, vpnDiscovery.devices) { lanList, vpnList ->
                        mergeDiscoveredDevices(lanList, vpnList)
                    }.collect { _devices.value = it }
                }
                _trusted.value = trustStore.snapshot()

                acceptJob = launch {
                    while (!sock.isClosed) {
                        try {
                            val client = sock.accept()
                            launch { acceptIncoming(Connection.forIncoming(client, identity)) }
                        } catch (e: Exception) {
                            if (!sock.isClosed) Log.e(TAG, "accept failed", e)
                            break
                        }
                    }
                }
                // 每秒采样会话吞吐，喂给传输页速度柱状图
                throughputJob = launch {
                    while (true) {
                        delay(1000)
                        sampleThroughput()
                    }
                }
                _isStarting.value = false
            } catch (e: Exception) {
                Log.e(TAG, "start failed", e)
                _lastError.value = e.message ?: context.getString(R.string.engine_start_failed)
                _isStarting.value = false
            }
        }
    }

    fun stop() {
        listener?.close()
        listener = null
        _listenPort.value = 0
        discovery.stop()
        vpnDiscovery.stop()
        devicesJob?.cancel()
        acceptJob?.cancel()
        throughputJob?.cancel()
        _sessionThroughput.value = SessionThroughput()
        val active = contexts.values.toList()
        contexts.clear()
        _pairingTargets.value = emptySet()
        for (ctx in active) ctx.connection.close()
        _devices.value = emptyList()
        _isStarting.value = false
    }

    /** UI 调用：消费最近一条错误（关 snack 时用）。 */
    fun clearLastError() { _lastError.value = null }

    private fun reportError(message: String) {
        _lastError.value = message
    }

    // MARK: - 历史管理

    fun removeHistoryItem(id: UUID) {
        _history.value = _history.value.filter { it.id != id }
        saveHistory()
    }

    fun clearHistory() {
        _history.value = emptyList()
        saveHistory()
    }

    /** 后台整表覆盖写 history.json。每次历史新增 / 状态更新 / 删除后调用。 */
    private fun saveHistory() {
        val snapshot = _history.value
        scope.launch { historyStore.save(snapshot) }
    }

    // MARK: - 出方：文本

    fun sendText(device: Device, content: String) {
        val item = HistoryItem(
            peer = device,
            direction = TransferDirection.OUTGOING,
            kind = HistoryKind.Text(content),
            status = TransferStatus.Pending,
        )
        insertHistory(item)

        val ctx = ConnectionContext(
            connection = newOutgoingConnection(device) ?: return failHistory(item.id, context.getString(R.string.engine_no_ip)),
            role = ConnectionContext.Role.Client(device, ConnectionContext.Payload.Text(content)),
            state = ConnectionContext.State.AwaitingHelloAck,
        ).apply { historyId = item.id }
        contexts[ctx.id] = ctx
        startConnection(ctx)
    }

    // MARK: - 出方：剪贴板

    /**
     * 显式剪贴板推送（用户主动触发，非后台静默同步）。复用与 TEXT 相同的连接
     * 生命周期：建出方连接 → HELLO/ACK → CLIPBOARD → 关。不写入文件历史。
     * kind ∈ {text|link|code}，由调用方按内容判定。
     */
    fun pushClipboard(device: Device, content: String, kind: String) {
        if (content.isEmpty()) return
        val ctx = ConnectionContext(
            connection = newOutgoingConnection(device) ?: return,
            role = ConnectionContext.Role.Client(device, ConnectionContext.Payload.Clipboard(content, kind)),
            state = ConnectionContext.State.AwaitingHelloAck,
        )
        contexts[ctx.id] = ctx
        startConnection(ctx)
    }

    // MARK: - 出方：文件

    /** 批量发送：每个 file spec 独立 offer + 独立 history 条目，按顺序触发 sendFile。
     *  当前每文件新建一条连接；后续可改协议层批量。 */
    data class FileSpec(val sourceUri: Uri, val fileName: String, val fileSize: Long)

    fun sendFiles(device: Device, files: List<FileSpec>) {
        for (f in files) sendFile(device, f.sourceUri, f.fileName, f.fileSize)
    }

    fun sendFile(device: Device, sourceUri: Uri, fileName: String, fileSize: Long) {
        val item = HistoryItem(
            peer = device,
            direction = TransferDirection.OUTGOING,
            kind = HistoryKind.File(fileName, fileSize, sourceUri),
            status = TransferStatus.Pending,
        )
        insertHistory(item)
        val historyId = item.id

        scope.launch {
            val sha = try {
                computeSha256(sourceUri)
            } catch (e: Exception) {
                failHistory(historyId, context.getString(R.string.engine_read_file_failed, e.message ?: "")); return@launch
            }
            val conn = newOutgoingConnection(device)
                ?: return@launch failHistory(historyId, context.getString(R.string.engine_no_ip))
            val ctx = ConnectionContext(
                connection = conn,
                role = ConnectionContext.Role.Client(device, ConnectionContext.Payload.File(sourceUri, fileSize, sha, fileName)),
                state = ConnectionContext.State.AwaitingHelloAck,
            ).apply {
                this.historyId = historyId
                this.transferId = UUID.randomUUID()
                this.fileSize = fileSize
            }
            contexts[ctx.id] = ctx
            updateHistoryStatus(historyId, TransferStatus.WaitingApproval)
            startConnection(ctx)
        }
    }

    fun requestPairing(device: Device) {
        val connection = newOutgoingConnection(device) ?: return
        val pending = _pairingTargets.getAndUpdate { it + device.fingerprint }
        if (device.fingerprint in pending) {
            connection.close()
            return
        }
        val ctx = ConnectionContext(
            connection = connection,
            role = ConnectionContext.Role.Client(device, ConnectionContext.Payload.Pair),
            state = ConnectionContext.State.AwaitingHelloAck,
        )
        contexts[ctx.id] = ctx
        startConnection(ctx)
    }

    private fun newOutgoingConnection(device: Device): Connection? {
        val host = device.host ?: return null
        // defense-in-depth：建连构造（InetSocketAddress）对越界端口等会抛异常，
        // 这里兜底转 null，由调用方按"无法建连"处理，绝不让异常逃到主线程。
        return try {
            Connection.forOutgoing(host, device.port, identity, device.fingerprint)
        } catch (_: IllegalArgumentException) {
            null
        }
    }

    // MARK: - 决定

    fun respondToPairing(requestId: UUID, decision: PairingDecision) {
        val targetReq = _pendingPairings.value.firstOrNull { it.id == requestId } ?: return
        val fp = targetReq.peer.fingerprint
        _pendingPairings.update { pending -> pending.filter { it.id != requestId && it.peer.fingerprint != fp } }

        val matching = contexts.values.mapNotNull { c ->
            val s = c.state
            if (s is ConnectionContext.State.AwaitingPairApproval &&
                (s.request.id == requestId || s.request.peer.fingerprint == fp)) {
                c to s.request.peer
            } else null
        }
        if (matching.isEmpty()) return
        scope.launch {
            when (decision) {
                PairingDecision.REJECT -> matching.forEach { (c, _) -> closeContext(c.id, null) }
                PairingDecision.ALLOW_ONCE -> matching.forEach { (c, p) ->
                    c.sessionApproved = true
                    sendAckAndReady(c, p)
                }
                PairingDecision.TRUST -> {
                    trustStore.trust(fp, targetReq.peer.name)
                    _trusted.value = trustStore.snapshot()
                    matching.forEach { (c, p) ->
                        c.sessionApproved = true
                        sendAckAndReady(c, p, remembered = true)
                    }
                }
            }
        }
    }

    fun respondToFileOffer(offerId: UUID, accept: Boolean) {
        val offer = _pendingFileOffers.getAndUpdate { pending -> pending.filter { it.id != offerId } }
            .firstOrNull { it.id == offerId } ?: return

        val ctx = contexts.values.firstOrNull { it.pendingOfferId == offerId } ?: return
        scope.launch { resolveFileOffer(ctx, offer, accept) }
    }

    private suspend fun resolveFileOffer(ctx: ConnectionContext, offer: PendingFileOffer, accept: Boolean) {
        val offerId = offer.id
        if (!accept) {
            try {
                val body = MessageCodec.encode(FileRejectMessage(offerId.toString(), 0, "user_declined"))
                ctx.connection.send(MessageType.FILE_REJECT, body)
            } catch (_: Exception) {}
            closeContext(ctx.id, null)
            return
        }
        // 接受：开 file handle + 发 ACCEPT + 进入 receiving
        val saveFile = uniqueFile(defaultSaveDir(offer.peer), offer.fileName)
        try {
            val output = FileOutputStream(saveFile)
            ctx.output = output
            ctx.savedFile = saveFile
            ctx.fileSize = offer.fileSize
            ctx.expectedSha256 = offer.sha256
            ctx.transferId = offer.id
            ctx.pendingOfferId = null
            ctx.state = ConnectionContext.State.ReceivingFile

            val item = HistoryItem(
                peer = offer.peer,
                direction = TransferDirection.INCOMING,
                kind = HistoryKind.File(offer.fileName, offer.fileSize, Uri.fromFile(saveFile)),
                status = TransferStatus.Transferring(0, offer.fileSize),
            )
            insertHistory(item)
            ctx.historyId = item.id

            val body = MessageCodec.encode(FileAcceptMessage(offer.id.toString(), 0, 0))
            ctx.connection.send(MessageType.FILE_ACCEPT, body)
            // 零字节文件不会产生任何 FILE_CHUNK：立即完成，避免发送方与接收方互等死锁。
            if (offer.fileSize == 0L) finishReceive(ctx)
        } catch (e: Exception) {
            Log.e(TAG, "accept file failed", e)
            closeContext(ctx.id, e)
        }
    }

    fun revokeTrust(fingerprint: String) {
        trustStore.revoke(fingerprint)
        _trusted.value = trustStore.snapshot()
    }

    /**
     * 主动取消进行中的传输（发送方 / 接收方均可）。
     * 查到对应 ctx 后：接收态先关 fileHandle 删半成品 + 清 ResumeStore；
     * 发送/接收都发 FILE_CANCEL（whole transfer, index=null, reason=user_canceled）；
     * 关 ctx 并标 history Canceled。
     */
    /**
     * 重发失败 / 取消的发送项。查 outgoing 失败项，sourceUri 仍可读时调
     * sendFile 走完整流程（新建独立 history 条目，旧失败条目不动）。
     * 返回 true 表示触发了重发；false 表示找不到 / 不是文件 / 源失效。
     */
    fun retryTransfer(historyId: UUID): Boolean {
        val item = _history.value.firstOrNull { it.id == historyId } ?: return false
        if (item.direction != TransferDirection.OUTGOING) return false
        val file = item.kind as? HistoryKind.File ?: return false
        val uri = file.uri ?: return false
        // 尝试打开 input stream 验证可读
        val canOpen = try {
            context.contentResolver.openInputStream(uri)?.use { true } ?: false
        } catch (_: Exception) { false }
        if (!canOpen) return false
        sendFile(item.peer, uri, file.name, file.size)
        return true
    }

    fun cancelTransfer(historyId: UUID) {
        val ctx = contexts.values.firstOrNull { it.historyId == historyId } ?: return
        val transferId = ctx.transferId ?: historyId
        scope.launch {
            if (ctx.state is ConnectionContext.State.ReceivingFile) {
                try { ctx.output?.close() } catch (_: Exception) {}
                ctx.output = null
                ctx.savedFile?.delete()
                val peer = ctx.peer
                val expected = ctx.expectedSha256
                if (peer != null && expected != null) {
                    resumeStore.clear(peer.fingerprint, expected)
                }
            }
            try {
                val body = MessageCodec.encode(
                    FileCancelMessage(
                        transfer_id = transferId.toString(),
                        index = null,
                        reason = "user_canceled",
                    )
                )
                ctx.connection.send(MessageType.FILE_CANCEL, body)
            } catch (_: Exception) {}
            updateHistoryStatus(historyId, TransferStatus.Canceled)
            closeContext(ctx.id, null)
        }
    }

    // MARK: - 入站 + 连接启动

    private suspend fun acceptIncoming(conn: Connection) {
        val ctx = ConnectionContext(
            connection = conn,
            role = ConnectionContext.Role.Server,
            state = ConnectionContext.State.AwaitingHello,
        )
        contexts[ctx.id] = ctx
        val ctxId = ctx.id
        conn.start(
            onReady = { },
            onMessage = { type, body -> handleMessage(ctxId, type, body) },
            onClose = { err -> closeContext(ctxId, err) },
        )
    }

    private fun startConnection(ctx: ConnectionContext) {
        val ctxId = ctx.id
        ctx.connection.start(
            onReady = { sendInitialHello(ctxId) },
            onMessage = { type, body -> handleMessage(ctxId, type, body) },
            onClose = { err -> closeContext(ctxId, err) },
        )
    }

    // MARK: - 路由

    private suspend fun handleMessage(ctxId: UUID, type: Byte, body: ByteArray) {
        val ctx = contexts[ctxId] ?: return
        val state = ctx.state
        when {
            state is ConnectionContext.State.AwaitingHello && type == MessageType.HELLO ->
                serverReceivedHello(ctx, body)

            state is ConnectionContext.State.AwaitingHelloAck && type == MessageType.HELLO_ACK ->
                clientReceivedAck(ctx, body)

            state is ConnectionContext.State.AwaitingFileAccept && type == MessageType.FILE_ACCEPT ->
                clientStartSending(ctx, body)

            state is ConnectionContext.State.AwaitingFileAccept && type == MessageType.FILE_REJECT -> {
                val reason = runCatching { MessageCodec.decode<FileRejectMessage>(body).reason }.getOrDefault("rejected")
                ctx.historyId?.let { updateHistoryStatus(it, TransferStatus.Failed(context.getString(R.string.engine_peer_rejected, reason))) }
                closeContext(ctxId, null)
            }

            state is ConnectionContext.State.SendingFile && type == MessageType.FILE_COMPLETE -> {
                ctx.historyId?.let { updateHistoryStatus(it, TransferStatus.Completed) }
                closeContext(ctxId, null)
            }

            state is ConnectionContext.State.Ready && type == MessageType.TEXT ->
                handleReceivedText(ctx, body)

            state is ConnectionContext.State.Ready && type == MessageType.CLIPBOARD ->
                handleReceivedClipboard(ctx, body)

            state is ConnectionContext.State.Ready && type == MessageType.FILE_OFFER ->
                handleReceivedFileOffer(ctx, body)

            state is ConnectionContext.State.ReceivingFile && type == MessageType.FILE_CHUNK ->
                handleReceivedChunk(ctx, body)

            type == MessageType.FILE_CANCEL -> {
                // 对端取消：接收态需删半成品 + 清 ResumeStore，避免之后被误判为可续传。
                if (ctx.state is ConnectionContext.State.ReceivingFile) {
                    try { ctx.output?.close() } catch (_: Exception) {}
                    ctx.output = null
                    ctx.savedFile?.delete()
                    val peer = ctx.peer
                    val expected = ctx.expectedSha256
                    if (peer != null && expected != null) {
                        resumeStore.clear(peer.fingerprint, expected)
                    }
                }
                ctx.historyId?.let { updateHistoryStatus(it, TransferStatus.Canceled) }
                closeContext(ctxId, null)
            }

            type == MessageType.PING ->
                try { ctx.connection.send(MessageType.PONG, "{}".toByteArray(Charsets.UTF_8)) } catch (_: Exception) {}

            type == MessageType.PONG -> { /* no-op */ }

            else -> {
                if (!MessageType.isKnown(type)) {
                    // 未识别 type：按 transport.md 丢弃该帧、继续读，不关连接（前向兼容）。
                    Log.i(TAG, "ignore unknown type=$type")
                } else {
                    Log.i(TAG, "drop type=$type in state=$state")
                    closeContext(ctxId, null)
                }
            }
        }
    }

    // MARK: - HELLO 握手

    private suspend fun sendInitialHello(ctxId: UUID) {
        val ctx = contexts[ctxId] ?: return
        val hello = HelloMessage(
            id = identity.id,
            name = displayName,
            os = DeviceOS.current.raw,
            model = model,
            fp = identity.fingerprint,
            protocol_versions = listOf(1),
        )
        try {
            ctx.connection.send(MessageType.HELLO, MessageCodec.encode(hello))
        } catch (e: Exception) {
            closeContext(ctxId, e)
        }
    }

    private suspend fun serverReceivedHello(ctx: ConnectionContext, body: ByteArray) {
        val hello = runCatching { MessageCodec.decode<HelloMessage>(body) }.getOrNull()
        if (hello == null) { closeContext(ctx.id, null); return }
        val fingerprint = ctx.connection.authenticatedFingerprint
        if (fingerprint == null || !fingerprint.equals(hello.fp, ignoreCase = true) || 1 !in hello.protocol_versions) {
            closeContext(ctx.id, null)
            return
        }
        val os = DeviceOS.parse(hello.os) ?: DeviceOS.LINUX
        val peer = Device(
            id = hello.id, name = hello.name, os = os,
            model = hello.model, fingerprint = fingerprint,
            port = 0, protocolVersion = 1,
        )
        ctx.peer = peer

        if (trustStore.isTrusted(fingerprint)) {
            trustStore.touch(fingerprint)
            _trusted.value = trustStore.snapshot()
            sendAckAndReady(ctx, peer, remembered = true)
        } else {
            val existing = _pendingPairings.value.firstOrNull { it.peer.fingerprint == fingerprint }
            if (existing != null) {
                ctx.state = ConnectionContext.State.AwaitingPairApproval(existing)
            } else {
                val req = PendingPairing(peer = peer)
                ctx.state = ConnectionContext.State.AwaitingPairApproval(req)
                _pendingPairings.update { it + req }
            }
        }
    }

    private suspend fun sendAckAndReady(ctx: ConnectionContext, peer: Device, remembered: Boolean = false) {
        val ack = HelloAckMessage(
            id = identity.id,
            name = displayName,
            os = DeviceOS.current.raw,
            model = model,
            fp = identity.fingerprint,
            protocol_versions = listOf(1),
            selected_version = 1,
            pairing_remembered = remembered,
        )
        try {
            ctx.peer = peer
            ctx.state = ConnectionContext.State.Ready
            ctx.connection.send(MessageType.HELLO_ACK, MessageCodec.encode(ack))
        } catch (e: Exception) {
            closeContext(ctx.id, e)
        }
    }

    private suspend fun clientReceivedAck(ctx: ConnectionContext, body: ByteArray) {
        val ack = runCatching { MessageCodec.decode<HelloAckMessage>(body) }.getOrNull()
            ?: return closeContext(ctx.id, null)
        val role = ctx.role as? ConnectionContext.Role.Client ?: return closeContext(ctx.id, null)
        val fingerprint = ctx.connection.authenticatedFingerprint
        if (fingerprint == null || !fingerprint.equals(ack.fp, ignoreCase = true) ||
            !fingerprint.equals(role.target.fingerprint, ignoreCase = true) ||
            ack.selected_version != 1 || 1 !in ack.protocol_versions) {
            Log.i(TAG, "server fp mismatch"); closeContext(ctx.id, null); return
        }
        ctx.peer = role.target
        if (ack.pairing_remembered == true) {
            trustStore.trust(fingerprint, role.target.name)
            _trusted.value = trustStore.snapshot()
        }

        when (val payload = role.payload) {
            ConnectionContext.Payload.Pair -> {
                closeContext(ctx.id, null)
            }
            is ConnectionContext.Payload.Text -> {
                val msg = TextMessage(
                    id = UUID.randomUUID().toString(),
                    content = payload.content,
                    ts = System.currentTimeMillis() / 1000,
                )
                try {
                    ctx.connection.send(MessageType.TEXT, MessageCodec.encode(msg))
                    ctx.historyId?.let { updateHistoryStatus(it, TransferStatus.Completed) }
                    delay(200)
                    closeContext(ctx.id, null)
                } catch (e: Exception) {
                    ctx.historyId?.let { updateHistoryStatus(it, TransferStatus.Failed(e.message ?: "error")) }
                    closeContext(ctx.id, e)
                }
            }
            is ConnectionContext.Payload.Clipboard -> {
                val msg = ClipboardMessage(
                    id = UUID.randomUUID().toString(),
                    content = payload.content,
                    kind = payload.kind,
                    ts = System.currentTimeMillis() / 1000,
                )
                try {
                    ctx.connection.send(MessageType.CLIPBOARD, MessageCodec.encode(msg))
                    delay(200)
                    closeContext(ctx.id, null)
                } catch (e: Exception) {
                    closeContext(ctx.id, e)
                }
            }
            is ConnectionContext.Payload.File -> {
                val tid = ctx.transferId ?: UUID.randomUUID().also { ctx.transferId = it }
                val offer = FileOfferMessage(
                    transfer_id = tid.toString(),
                    files = listOf(FileMeta(0, payload.fileName, payload.fileSize, payload.sha256)),
                )
                try {
                    ctx.connection.send(MessageType.FILE_OFFER, MessageCodec.encode(offer))
                    ctx.state = ConnectionContext.State.AwaitingFileAccept
                } catch (e: Exception) {
                    ctx.historyId?.let { updateHistoryStatus(it, TransferStatus.Failed(e.message ?: "error")) }
                    closeContext(ctx.id, e)
                }
            }
        }
    }

    // MARK: - 文件发送

    private suspend fun clientStartSending(ctx: ConnectionContext, acceptBody: ByteArray) {
        val role = ctx.role as? ConnectionContext.Role.Client ?: return
        val payload = role.payload as? ConnectionContext.Payload.File ?: return

        // 解析 FILE_ACCEPT.resume_offset；接收端若有半成品文件会要求从该 offset 起发。
        val resumeOffset: Long = runCatching {
            MessageCodec.decode<FileAcceptMessage>(acceptBody).resume_offset
        }.getOrDefault(0L).coerceIn(0L, payload.fileSize)

        try {
            val input = context.contentResolver.openInputStream(payload.sourceUri)
                ?: throw java.io.IOException("cannot open input")
            if (resumeOffset > 0) {
                // InputStream.skip 不保证一次跳完，循环到位
                var remaining = resumeOffset
                while (remaining > 0) {
                    val skipped = input.skip(remaining)
                    if (skipped <= 0) throw java.io.IOException("skip to $resumeOffset failed")
                    remaining -= skipped
                }
                Log.i(TAG, "resume send from offset=$resumeOffset/${payload.fileSize}")
            }
            ctx.input = input
            ctx.sentBytes = resumeOffset
            ctx.state = ConnectionContext.State.SendingFile
            ctx.historyId?.let {
                updateHistoryStatus(it, TransferStatus.Transferring(resumeOffset, payload.fileSize))
            }
            scope.launch { streamChunks(ctx) }
        } catch (e: Exception) {
            ctx.historyId?.let { updateHistoryStatus(it, TransferStatus.Failed(e.message ?: "error")) }
            closeContext(ctx.id, e)
        }
    }

    private suspend fun streamChunks(ctx: ConnectionContext) = withContext(Dispatchers.IO) {
        val input = ctx.input ?: return@withContext
        val tid = ctx.transferId ?: return@withContext
        val fileSize = ctx.fileSize
        val buf = ByteArray(CHUNK_SIZE)
        // 起点：续传时 ctx.sentBytes > 0；input 已 skip 到对应位置（见 clientStartSending）。
        var offset = ctx.sentBytes

        while (offset < fileSize && !ctx.connection.isClosed) {
            val toRead = minOf(CHUNK_SIZE.toLong(), fileSize - offset).toInt()
            val n = try { input.read(buf, 0, toRead) } catch (e: Exception) {
                ctx.historyId?.let { updateHistoryStatus(it, TransferStatus.Failed(e.message ?: "error")) }
                closeContext(ctx.id, e); return@withContext
            }
            if (n <= 0) break
            val data = if (n == buf.size) buf else buf.copyOf(n)
            val body = FileChunkHeader.encode(FileChunkHeader(tid, 0, offset), data)
            try {
                ctx.connection.send(MessageType.FILE_CHUNK, body)
            } catch (e: Exception) {
                ctx.historyId?.let { updateHistoryStatus(it, TransferStatus.Failed(e.message ?: "error")) }
                closeContext(ctx.id, e); return@withContext
            }
            offset += n
            ctx.sentBytes = offset
            recordProgress(ctx, offset, fileSize)
            ctx.historyId?.let { updateHistoryStatus(it, TransferStatus.Transferring(offset, fileSize)) }
        }
        try { input.close() } catch (_: Exception) {}
        ctx.input = null
        // 等对端 FILE_COMPLETE
    }

    // MARK: - 接收

    private fun handleReceivedText(ctx: ConnectionContext, body: ByteArray) {
        val peer = ctx.peer ?: return
        val text = runCatching { MessageCodec.decode<TextMessage>(body) }.getOrNull() ?: return
        // 重放保护：同一 (peer, text.id) 5 分钟内重复 → 丢弃，避免重复入库 / 重复角标。
        if (isReplay(peer.fingerprint, text.id)) {
            Log.i(TAG, "drop replayed TEXT id=${text.id}")
            return
        }
        insertHistory(
            HistoryItem(
                peer = peer,
                direction = TransferDirection.INCOMING,
                kind = HistoryKind.Text(text.content),
                status = TransferStatus.Completed,
            )
        )
        _unreadByPeer.value = _unreadByPeer.value +
            (peer.fingerprint to ((_unreadByPeer.value[peer.fingerprint] ?: 0) + 1))
    }

    private fun handleReceivedClipboard(ctx: ConnectionContext, body: ByteArray) {
        val peer = ctx.peer ?: return
        val msg = runCatching { MessageCodec.decode<ClipboardMessage>(body) }.getOrNull() ?: return
        val entry = ClipboardEntry(
            peerName = peer.name,
            content = msg.content,
            kind = msg.kind,
        )
        _clipboardInbox.value = (listOf(entry) + _clipboardInbox.value).take(50)
    }

    private suspend fun handleReceivedFileOffer(ctx: ConnectionContext, body: ByteArray) {
        val peer = ctx.peer ?: return
        val offer = runCatching { MessageCodec.decode<FileOfferMessage>(body) }.getOrNull() ?: return
        // 文件数上限：超过 spec 上限直接关连接，避免海量 index 触发放大的 FILE_REJECT 与内存压力。
        if (offer.files.size > MAX_OFFER_FILES) {
            Log.w(TAG, "FILE_OFFER files ${offer.files.size} over cap $MAX_OFFER_FILES, closing")
            closeContext(ctx.id, null); return
        }
        val first = offer.files.firstOrNull() ?: return
        val tid = runCatching { UUID.fromString(offer.transfer_id) }.getOrNull() ?: return
        // 重放保护：同一 (peer, transfer_id) 5 分钟内重复 → 丢弃，避免重复弹接收审批。
        if (isReplay(peer.fingerprint, offer.transfer_id)) {
            Log.i(TAG, "drop replayed FILE_OFFER transfer_id=${offer.transfer_id}")
            return
        }

        // 当前为单文件接收：对多文件 offer 的其余 index 逐个回 FILE_REJECT，避免静默丢弃
        // 导致发送端无限等待未被应答的文件（messages.md：每个 index 都应有 ACCEPT/REJECT）。
        if (offer.files.size > 1) {
            for (extra in offer.files.drop(1)) {
                try {
                    val rej = MessageCodec.encode(
                        FileRejectMessage(offer.transfer_id, extra.index, "multi_file_unsupported")
                    )
                    ctx.connection.send(MessageType.FILE_REJECT, rej)
                } catch (_: Exception) {}
            }
            Log.w(TAG, "FILE_OFFER 含 ${offer.files.size} 个文件，仅接收第一个，其余已拒绝")
        }

        // 命中 ResumeStore 且半成品仍在 → 自动接受，发 resume_offset > 0；否则走正常审批。
        val resume = resumeStore.find(peer.fingerprint, first.sha256)
        if (_autoAcceptFromTrusted.value && trustStore.isTrusted(peer.fingerprint) && resume != null &&
            resume.fileSize == first.size &&
            resume.bytesDone < first.size &&
            File(resume.savedPath).exists()) {
            if (startAutoResumeReceive(ctx, peer, tid, first, resume)) return
            // 自动续传打开失败 → 落到正常审批流程
            resumeStore.clear(peer.fingerprint, first.sha256)
        }

        val pending = PendingFileOffer(
            id = tid, peer = peer,
            fileName = sanitizeReceivedName(first.name), fileSize = first.size, sha256 = first.sha256,
        )
        if (ctx.sessionApproved || (_autoAcceptFromTrusted.value && trustStore.isTrusted(peer.fingerprint))) {
            resolveFileOffer(ctx, pending, true)
        } else {
            ctx.pendingOfferId = pending.id
            _pendingFileOffers.update { it + pending }
        }
    }

    /** 命中 ResumeStore：复用 savedFile，append 模式开 output，发 FILE_ACCEPT 带 resume_offset。返回 true 表示已接管（成功进入续传态，或已 close 上下文）。 */
    private suspend fun startAutoResumeReceive(
        ctx: ConnectionContext,
        peer: Device,
        transferId: UUID,
        meta: FileMeta,
        record: ResumeRecord,
    ): Boolean {
        val saveFile = File(record.savedPath)

        // Stage 1: 只做 IO 准备 — 失败时 ctx 未被任何修改，调用方可走正常审批流程。
        val output: FileOutputStream = try {
            java.io.RandomAccessFile(saveFile, "rw").use { it.setLength(record.bytesDone) }
            FileOutputStream(saveFile, /*append=*/ true)
        } catch (e: Exception) {
            Log.e(TAG, "auto-resume prep failed", e)
            return false
        }

        // Stage 2: 提交到 ctx + 发 FILE_ACCEPT。从这里开始 ctx 已进入 ReceivingFile，
        // send 失败也必须关上下文（不能回到 Ready），否则后续 chunk 会写到错地方。
        ctx.output = output
        ctx.savedFile = saveFile
        ctx.fileSize = meta.size
        ctx.expectedSha256 = meta.sha256
        ctx.transferId = transferId
        ctx.pendingOfferId = null
        ctx.receivedBytes = record.bytesDone
        ctx.lastPersistedBytes = record.bytesDone
        ctx.state = ConnectionContext.State.ReceivingFile

        val item = HistoryItem(
            peer = peer,
            direction = TransferDirection.INCOMING,
            kind = HistoryKind.File(meta.name, meta.size, Uri.fromFile(saveFile)),
            status = TransferStatus.Transferring(record.bytesDone, meta.size),
        )
        insertHistory(item)
        ctx.historyId = item.id

        return try {
            val acceptBody = MessageCodec.encode(FileAcceptMessage(transferId.toString(), 0, record.bytesDone))
            ctx.connection.send(MessageType.FILE_ACCEPT, acceptBody)
            Log.i(TAG, "auto-resume: ${record.fileName} from ${record.bytesDone}/${meta.size}")
            true
        } catch (e: Exception) {
            Log.e(TAG, "auto-resume send accept failed", e)
            closeContext(ctx.id, e)
            true
        }
    }

    private suspend fun handleReceivedChunk(ctx: ConnectionContext, body: ByteArray) {
        val (_, data) = FileChunkHeader.decode(body) ?: return
        val output = ctx.output ?: return
        // 硬上限：单个 chunk data 段超过 4 MiB 视为违规，发 FILE_CANCEL(oversize) 并断连，
        // 避免恶意端用超规 chunk 触发大块一次性分配（transport.md）。
        if (data.size > MAX_CHUNK_DATA) {
            Log.w(TAG, "oversize chunk ${data.size} > $MAX_CHUNK_DATA, aborting")
            val tid = ctx.transferId
            if (tid != null) {
                try {
                    val cancel = MessageCodec.encode(
                        FileCancelMessage(transfer_id = tid.toString(), index = null, reason = "oversize")
                    )
                    ctx.connection.send(MessageType.FILE_CANCEL, cancel)
                } catch (_: Exception) {}
            }
            try { ctx.output?.close() } catch (_: Exception) {}
            ctx.output = null
            ctx.savedFile?.delete()
            val peer = ctx.peer
            val expected = ctx.expectedSha256
            if (peer != null && expected != null) resumeStore.clear(peer.fingerprint, expected)
            ctx.historyId?.let { updateHistoryStatus(it, TransferStatus.Failed(context.getString(R.string.engine_chunk_too_large))) }
            closeContext(ctx.id, null)
            return
        }
        try {
            output.write(data)
        } catch (e: Exception) {
            ctx.historyId?.let { updateHistoryStatus(it, TransferStatus.Failed(e.message ?: "error")) }
            closeContext(ctx.id, e); return
        }
        ctx.receivedBytes += data.size
        recordProgress(ctx, ctx.receivedBytes, ctx.fileSize)
        ctx.historyId?.let {
            updateHistoryStatus(it, TransferStatus.Transferring(ctx.receivedBytes, ctx.fileSize))
        }

        // 增量持久化：每写满 RESUME_PERSIST_INTERVAL 字节刷一次 ResumeStore。
        if (ctx.receivedBytes - ctx.lastPersistedBytes >= RESUME_PERSIST_INTERVAL &&
            ctx.receivedBytes < ctx.fileSize) {
            val saved = ctx.savedFile
            val expected = ctx.expectedSha256
            val tid = ctx.transferId
            val peer = ctx.peer
            if (saved != null && expected != null && tid != null && peer != null) {
                ctx.lastPersistedBytes = ctx.receivedBytes
                resumeStore.upsert(
                    ResumeRecord(
                        peerFingerprint = peer.fingerprint,
                        transferId = tid.toString(),
                        fileName = saved.name,
                        fileSize = ctx.fileSize,
                        sha256 = expected,
                        savedPath = saved.absolutePath,
                        bytesDone = ctx.receivedBytes,
                        updatedAt = System.currentTimeMillis(),
                    )
                )
            }
        }

        if (ctx.receivedBytes >= ctx.fileSize) {
            finishReceive(ctx)
        }
    }

    /** 接收完成（含零字节文件）：关 output、校验 SHA、发 FILE_COMPLETE、标完成、关连接。 */
    private suspend fun finishReceive(ctx: ConnectionContext) {
        try { ctx.output?.close() } catch (_: Exception) {}
        ctx.output = null
        // 校验
        val saved = ctx.savedFile
        val expected = ctx.expectedSha256
        if (saved != null && expected != null) {
            val actual = try { computeSha256OfFile(saved) } catch (_: Exception) { "" }
            if (actual != expected) {
                ctx.historyId?.let { updateHistoryStatus(it, TransferStatus.Failed(context.getString(R.string.engine_checksum_failed))) }
                saved.delete()
                ctx.peer?.let { resumeStore.clear(it.fingerprint, expected) }
                closeContext(ctx.id, null); return
            }
            // 完成 → 清掉 ResumeStore 中对应记录
            ctx.peer?.let { resumeStore.clear(it.fingerprint, expected) }
        }
        try {
            val tid = ctx.transferId
            if (tid != null) {
                val complete = FileCompleteMessage(tid.toString(), 0)
                ctx.connection.send(MessageType.FILE_COMPLETE, MessageCodec.encode(complete))
            }
        } catch (_: Exception) {}
        ctx.historyId?.let { updateHistoryStatus(it, TransferStatus.Completed) }
        delay(150)
        closeContext(ctx.id, null)
    }

    // MARK: - 关闭与辅助

    private suspend fun closeContext(id: UUID, t: Throwable?) {
        val ctx = contexts.remove(id) ?: return
        val role = ctx.role
        if (role is ConnectionContext.Role.Client && role.payload == ConnectionContext.Payload.Pair) {
            _pairingTargets.update { it - role.target.fingerprint }
        }
        val state = ctx.state
        if (state is ConnectionContext.State.AwaitingHelloAck || state is ConnectionContext.State.AwaitingFileAccept) {
            ctx.historyId?.let { historyId ->
                val item = _history.value.firstOrNull { it.id == historyId }
                if (item?.status == TransferStatus.Pending || item?.status == TransferStatus.WaitingApproval) {
                    failHistory(historyId, t?.message ?: context.getString(R.string.engine_conn_lost))
                }
            }
        }
        if (state is ConnectionContext.State.AwaitingPairApproval) {
            val stillWaiting = contexts.values.any {
                val s = it.state
                s is ConnectionContext.State.AwaitingPairApproval && s.request.id == state.request.id
            }
            if (!stillWaiting) {
                _pendingPairings.update { pending -> pending.filter { it.id != state.request.id } }
            }
        }
        ctx.pendingOfferId?.let { pid ->
            _pendingFileOffers.update { pending -> pending.filter { it.id != pid } }
        }

        // 接收态被异常关闭（output 仍持有 + 字节未收齐）→ 视为「连接中断」：
        //   1) 最后再刷一次 receivedBytes 到 ResumeStore（增量持久化以来可能又写了几 chunks）
        //   2) history 状态标「连接中断 · 等待续传」
        // ResumeRecord 不在这里删 —— 等下次 FILE_OFFER 按 sha256 命中再用。
        if (state is ConnectionContext.State.ReceivingFile &&
            ctx.output != null &&
            ctx.receivedBytes < ctx.fileSize) {
            val saved = ctx.savedFile
            val expected = ctx.expectedSha256
            val tid = ctx.transferId
            val peer = ctx.peer
            if (saved != null && expected != null && tid != null && peer != null &&
                ctx.receivedBytes > 0 && ctx.receivedBytes > ctx.lastPersistedBytes) {
                resumeStore.upsert(
                    ResumeRecord(
                        peerFingerprint = peer.fingerprint,
                        transferId = tid.toString(),
                        fileName = saved.name,
                        fileSize = ctx.fileSize,
                        sha256 = expected,
                        savedPath = saved.absolutePath,
                        bytesDone = ctx.receivedBytes,
                        updatedAt = System.currentTimeMillis(),
                    )
                )
            }
            ctx.historyId?.let { updateHistoryStatus(it, TransferStatus.Failed(context.getString(R.string.engine_conn_lost_resumable))) }
        } else if (state is ConnectionContext.State.SendingFile &&
                   ctx.sentBytes < ctx.fileSize) {
            // 发送态意外断开 — UI 标失败，用户可从历史重发。
            ctx.historyId?.let { updateHistoryStatus(it, TransferStatus.Failed(context.getString(R.string.engine_conn_lost))) }
        }

        try { ctx.input?.close() } catch (_: Exception) {}
        try { ctx.output?.close() } catch (_: Exception) {}
        ctx.state = ConnectionContext.State.Closed
        ctx.connection.close()
        if (t != null) Log.d(TAG, "ctx $id closed: ${t.message}")
    }

    private fun insertHistory(item: HistoryItem) {
        _history.value = listOf(item) + _history.value
        saveHistory()
    }

    private fun updateHistoryStatus(id: UUID, status: TransferStatus) {
        _history.value = _history.value.map {
            if (it.id == id) it.copy(status = status) else it
        }
        // 终态：清掉速率指标，UI 上 speed/ETA 立即消失。
        val terminal = status is TransferStatus.Completed
            || status is TransferStatus.Failed
            || status is TransferStatus.Canceled
        if (terminal && _transferMetrics.value.containsKey(id)) {
            _transferMetrics.value = _transferMetrics.value - id
        }
        // Transferring 是高频进度刷新（每 chunk 一次），且落盘后 load 会被 normalize 成「中断」，
        // 逐 chunk 写盘纯属 IO 浪费。仅在非进行中态（terminal / Pending / WaitingApproval）持久化。
        if (status !is TransferStatus.Transferring) saveHistory()
    }

    /**
     * ctx 累计字节变化时调一下，刷新 EMA 字节/秒 + ETA 到 `_transferMetrics[historyId]`。
     * 节流：相邻样本至少 100ms（chunk 触发频率太快会抖到无意义）；α=0.3 指数平滑。
     */
    private fun recordProgress(ctx: ConnectionContext, currentBytes: Long, totalBytes: Long) {
        val hid = ctx.historyId ?: return
        val nowNs = System.nanoTime()
        val prevNs = ctx.lastSampleNanos
        val prevBytes = ctx.lastSampleBytes
        if (prevNs != 0L) {
            val dtNs = nowNs - prevNs
            if (dtNs < 100_000_000L) return // 100ms 节流
            if (currentBytes >= prevBytes) {
                val inst = (currentBytes - prevBytes).toDouble() / (dtNs.toDouble() / 1_000_000_000.0)
                ctx.emaBytesPerSec = if (ctx.emaBytesPerSec == 0.0) inst
                                    else 0.3 * inst + 0.7 * ctx.emaBytesPerSec
            }
        }
        ctx.lastSampleNanos = nowNs
        ctx.lastSampleBytes = currentBytes

        val bps = ctx.emaBytesPerSec
        val eta = if (bps > 1.0 && totalBytes > currentBytes) {
            (totalBytes - currentBytes).toDouble() / bps
        } else null
        _transferMetrics.value = _transferMetrics.value + (hid to TransferMetrics(bps, eta))
    }

    /** 每秒一次：把进行中传输的瞬时速率按方向汇总成一个时间桶，推入环形序列。 */
    private fun sampleThroughput() {
        val metrics = _transferMetrics.value
        var up = 0.0
        var down = 0.0
        for (h in _history.value) {
            if (h.status !is TransferStatus.Transferring) continue
            val m = metrics[h.id] ?: continue
            if (h.direction == TransferDirection.OUTGOING) up += m.bytesPerSec else down += m.bytesPerSec
        }
        val cur = _sessionThroughput.value
        _sessionThroughput.value = SessionThroughput(
            up = (cur.up + up).takeLast(32),
            down = (cur.down + down).takeLast(32),
        )
    }

    private fun failHistory(id: UUID, reason: String) {
        updateHistoryStatus(id, TransferStatus.Failed(reason))
        reportError(reason)
    }

    // sha256

    private suspend fun computeSha256(uri: Uri): String = withContext(Dispatchers.IO) {
        val digest = MessageDigest.getInstance("SHA-256")
        val input = context.contentResolver.openInputStream(uri)
            ?: throw java.io.IOException("cannot open uri")
        input.use {
            val buf = ByteArray(1024 * 1024)
            while (true) {
                val n = it.read(buf)
                if (n <= 0) break
                digest.update(buf, 0, n)
            }
        }
        digest.digest().joinToString("") { "%02x".format(it) }
    }

    private fun computeSha256OfFile(file: File): String {
        val digest = MessageDigest.getInstance("SHA-256")
        FileInputStream(file).use {
            val buf = ByteArray(1024 * 1024)
            while (true) {
                val n = it.read(buf)
                if (n <= 0) break
                digest.update(buf, 0, n)
            }
        }
        return digest.digest().joinToString("") { "%02x".format(it) }
    }

    // 保存路径
    private fun defaultSaveDir(peer: Device): File {
        val base = context.getExternalFilesDir(null) ?: context.filesDir
        // 对端可控的 name 作目录分量也可能含 .. / 分隔符 → 净化，防保存目录整体逃逸。
        val name = sanitizeReceivedName(peer.name.ifEmpty { peer.id })
        val dir = File(File(base, "MeshDrop"), name)
        dir.mkdirs()
        return dir
    }

    /**
     * 把对端可控的文件名收敛成安全的单段文件名：取最后一段（按 / 与 \ 切分），剔除控制字符，
     * 拒绝 . / .. / 空（回退 file-<uuid>）。messages.md:84 要求 name 不含路径分隔符；此处兜底
     * 防止 .. / 绝对路径把接收文件写到下载目录之外（路径穿越）。
     */
    private fun sanitizeReceivedName(raw: String): String {
        val last = raw.substringAfterLast('/').substringAfterLast('\\').trim().trim('\u0000')
        val cleaned = last.filter { !it.isISOControl() }
        return if (cleaned.isEmpty() || cleaned == "." || cleaned == "..") "file-${UUID.randomUUID()}" else cleaned
    }

    private fun uniqueFile(dir: File, fileName: String): File {
        // defense-in-depth：即便上游已净化，落盘汇聚点再兜底一次，确保只在 dir 内创建。
        val safe = sanitizeReceivedName(fileName)
        var candidate = File(dir, safe)
        if (!candidate.exists()) return candidate
        val base = safe.substringBeforeLast('.')
        val ext = safe.substringAfterLast('.', "")
        var n = 1
        while (true) {
            val name = if (ext.isEmpty()) "$base ($n)" else "$base ($n).$ext"
            candidate = File(dir, name)
            if (!candidate.exists()) return candidate
            n++
        }
    }

    companion object {
        internal fun mergeDiscoveredDevices(lanList: List<Device>, vpnList: List<Device>): List<Device> {
            val byKey = LinkedHashMap<String, Device>()
            val seenIds = HashSet<String>()
            for (d in lanList) {
                val key = d.fingerprint.lowercase()
                byKey[key] = d
                seenIds.add(d.id.lowercase())
            }
            for (v in vpnList) {
                val key = v.fingerprint.lowercase()
                val existing = byKey[key]
                if (existing != null) {
                    if (existing.host.isNullOrBlank() && !v.host.isNullOrBlank()) {
                        byKey[key] = existing.copy(host = v.host, port = v.port, isVpn = true)
                    }
                } else if (v.id.lowercase() !in seenIds) {
                    byKey[key] = v
                    seenIds.add(v.id.lowercase())
                }
            }
            return byKey.values.sortedBy { it.name.lowercase() }
        }

        /**
         * 按内容粗判剪贴板 kind（与 Apple 端 clipKind 同口径）：
         * 以 http(s):// 开头且无空白 → link；含换行且出现代码特征字符 → code；否则 text。
         */
        fun clipKind(content: String): String {
            val trimmed = content.trim()
            if ((trimmed.startsWith("http://") || trimmed.startsWith("https://")) &&
                !trimmed.any { it.isWhitespace() }) {
                return "link"
            }
            if (trimmed.contains('\n') && trimmed.any { it in "{};=<>/" }) {
                return "code"
            }
            return "text"
        }
    }
}

// MARK: - ConnectionContext

class ConnectionContext(
    val id: UUID = UUID.randomUUID(),
    val connection: Connection,
    val role: Role,
    @Volatile var state: State,
) {
    sealed interface Role {
        data object Server : Role
        data class Client(val target: Device, val payload: Payload) : Role
    }

    sealed interface Payload {
        data object Pair : Payload
        data class Text(val content: String) : Payload
        data class Clipboard(val content: String, val kind: String) : Payload
        data class File(
            val sourceUri: Uri,
            val fileSize: Long,
            val sha256: String,
            val fileName: String,
        ) : Payload
    }

    sealed interface State {
        data object AwaitingHello : State
        data class AwaitingPairApproval(val request: PendingPairing) : State
        data object AwaitingHelloAck : State
        data object AwaitingFileAccept : State
        data object SendingFile : State
        data object Ready : State
        data object ReceivingFile : State
        data object Closed : State
    }

    @Volatile var peer: Device? = null
    @Volatile var sessionApproved: Boolean = false
    @Volatile var historyId: UUID? = null
    @Volatile var transferId: UUID? = null
    @Volatile var pendingOfferId: UUID? = null

    @Volatile var input: java.io.InputStream? = null
    @Volatile var output: OutputStream? = null
    @Volatile var fileSize: Long = 0
    @Volatile var sentBytes: Long = 0
    @Volatile var receivedBytes: Long = 0
    @Volatile var savedFile: File? = null
    @Volatile var expectedSha256: String? = null
    /** 接收方：上次写入 ResumeStore 的 bytesDone，用来限制持久化频率。 */
    @Volatile var lastPersistedBytes: Long = 0

    // 速率窗口：上次采样时刻 + 当时累计字节，用来算 Δbytes / Δtime。
    @Volatile var lastSampleNanos: Long = 0
    @Volatile var lastSampleBytes: Long = 0
    /** 指数移动平均字节/秒（α=0.3，足够平滑但不会僵硬滞后）。 */
    @Volatile var emaBytesPerSec: Double = 0.0
}
