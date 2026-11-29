//! 顶层引擎：单 task 模型，所有事件（用户命令 + 入站连接 + 连接事件）汇聚到
//! 同一 task 处理，状态无需锁，对外通过 watch::Receiver 暴露快照。

use crate::connection::{ConnEvent, Connection};
use crate::device::{Device, DeviceOS};
use crate::discovery::{self, DiscoveryHandle};
use crate::history::{format_bytes, HistoryItem, HistoryKind, HistoryStore, HISTORY_LIMIT, TransferDirection, TransferStatus};
use crate::identity::Identity;
use crate::protocol::*;
use crate::resume::{ResumeRecord, ResumeStore};
use crate::trust::TrustStore;
use crate::vpn_discovery::{self, VpnDiscoveryHandle, DEFAULT_TCP_PORT};
use anyhow::{Context, Result};
use log::{debug, info, warn};
use sha2::{Digest, Sha256};
use std::collections::HashMap;
use std::io::SeekFrom;
use std::path::{Path, PathBuf};
use std::sync::atomic::{AtomicBool, Ordering};
use std::sync::{Arc, Mutex};
use std::time::{Duration, Instant};
use tokio::fs::{File, OpenOptions};
use tokio::io::{AsyncReadExt, AsyncSeekExt, AsyncWriteExt};
use tokio::net::TcpListener;
use tokio::sync::{mpsc, oneshot, watch};
use uuid::Uuid;

const CHUNK_SIZE: usize = 256 * 1024;
const RESUME_PERSIST_INTERVAL: u64 = 4 * 1024 * 1024;

/// 重放去重窗口：protocol/security.md §重放保护要求 TEXT / FILE_OFFER 带 UUID id，
/// 接收方对 (peer_fp, message_id) 做 5 分钟窗口去重。
const REPLAY_WINDOW: Duration = Duration::from_secs(5 * 60);

/// 握手超时：连上后迟迟不进入 Ready / 文件态的连接，超过该时长即回收（防半开 DoS）。
const HANDSHAKE_TIMEOUT: Duration = Duration::from_secs(30);
/// 空闲超时：长时间无任何入站帧即关闭（释放句柄）。含 ReceivingFile——每个 FILE_CHUNK
/// 都刷新 last_activity，故"已接受但只发一半 / 不发 chunk"会在此超时被回收。
/// 仅 SendingFile 不受此限：发送方在推流期间通常收不到任何帧，last_activity 不更新。
const IDLE_TIMEOUT: Duration = Duration::from_secs(120);
/// 并发连接上限：同时存在的 ConnCtx 超过该数时拒绝新入站连接（防句柄 / 内存耗尽）。
const MAX_CONNECTIONS: usize = 256;
/// 单次 FILE_OFFER 文件数上限（transport.md：单次 offer 文件数 ≤ 1024）。
const MAX_OFFER_FILES: usize = 1024;

/// 入站 fp 必须是 32 位小写 hex（= SHA-256 公钥前 16 字节）。校验失败即拒绝该连接，
/// 避免恶意 fp 污染指纹显示与 trust.json 键。
fn is_valid_fingerprint(fp: &str) -> bool {
    fp.len() == 32 && fp.bytes().all(|b| matches!(b, b'0'..=b'9' | b'a'..=b'f'))
}

// ─── 公开类型 ──────────────────────────────────────────────────────────

#[derive(Debug, Clone)]
pub struct PendingPairing {
    pub id: Uuid,
    pub peer: Device,
}

#[derive(Debug, Clone)]
pub struct PendingFileOffer {
    pub id: Uuid,           // = transfer_id
    pub peer: Device,
    pub file_name: String,
    pub file_size: u64,
    pub sha256: String,
}

impl PendingFileOffer {
    pub fn formatted_size(&self) -> String { format_bytes(self.file_size) }
}

#[derive(Debug, Clone, Copy)]
pub enum PairingDecision { Reject, AllowOnce, Trust }

// ─── 引擎句柄 ──────────────────────────────────────────────────────────

#[derive(Clone)]
pub struct ShareEngine {
    pub identity: Arc<Identity>,
    pub display_name: String,
    pub model: Option<String>,
    pub listen_port: u16,
    pub trust_store: TrustStore,
    cmd_tx: mpsc::UnboundedSender<UserCmd>,
    devices_rx: watch::Receiver<Vec<Device>>,
    history_rx: watch::Receiver<Vec<HistoryItem>>,
    pending_pairings_rx: watch::Receiver<Vec<PendingPairing>>,
    pending_offers_rx: watch::Receiver<Vec<PendingFileOffer>>,
    transfer_metrics_rx: watch::Receiver<HashMap<Uuid, TransferMetrics>>,
    clipboard_rx: watch::Receiver<Vec<ClipboardEntry>>,
    throughput_rx: watch::Receiver<SessionThroughput>,
    /// 设置：收到已信任设备的文件 offer 时自动接受。句柄与主任务共享，持久化到配置文件。
    auto_accept: Arc<AtomicBool>,
    /// 附加式安全开关，全部默认安全值，不改变现有默认收发 / 配对行为。
    /// 见 desktop SOON 2/3/4/5。句柄与主任务共享（Arc），变更后持久化到 settings.json。
    flags: EngineFlags,
    /// 下载根目录覆盖。None=按对端名派生到 ~/Downloads/MeshDrop/<peer>（现状）。
    save_dir: Arc<Mutex<Option<PathBuf>>>,
    /// 局域网可见（mDNS 广告）状态。与主任务共享，set 时通过 UserCmd 驱动 discovery。
    visible_on_lan: Arc<AtomicBool>,
    /// VPN / 直连 IP 单播发现句柄。
    vpn_discovery: VpnDiscoveryHandle,
}

/// 引擎附加式开关集合。全部默认安全值：
/// - trusted_only: false（现状 = 未知 fp 走配对确认）
/// - auto_accept_stranger: false（现状 = 陌生 offer 不自动接受）
/// - verify_before_receive: 开启后，每个文件都由用户确认。
/// - confirm_stranger: 始终 true（TOFU 不可关；保留字段仅为持久化展示一致）
#[derive(Clone)]
struct EngineFlags {
    trusted_only: Arc<AtomicBool>,
    auto_accept_stranger: Arc<AtomicBool>,
    verify_before_receive: Arc<AtomicBool>,
    clipboard_sync: Arc<AtomicBool>,
}

impl EngineFlags {
    fn load() -> Self {
        let cfg = load_engine_config();
        Self {
            trusted_only: Arc::new(AtomicBool::new(cfg.trusted_only)),
            auto_accept_stranger: Arc::new(AtomicBool::new(cfg.auto_accept_stranger)),
            verify_before_receive: Arc::new(AtomicBool::new(cfg.verify_before_receive)),
            clipboard_sync: Arc::new(AtomicBool::new(cfg.clipboard_sync)),
        }
    }
}

/// 会话级吞吐时间序列：每秒一个桶，上行 / 下行 bytes/sec。最旧在前，最新在后，
/// 长度上限 [`TP_BUCKETS`]（不足时短）。供传输页速度柱状图绘制真实数据用。
#[derive(Clone, Debug, Default)]
pub struct SessionThroughput {
    pub up: Vec<f64>,
    pub down: Vec<f64>,
}

/// 吞吐环形缓冲保留的秒数（柱状图横轴长度）。
pub const TP_BUCKETS: usize = 32;

/// 剪贴板收件箱条目 —— 对端显式推来的剪贴板内容。
#[derive(Clone, Debug)]
pub struct ClipboardEntry {
    pub id: Uuid,
    pub peer_name: String,
    pub content: String,
    pub kind: String,        // text | link | code
    pub received_at_ms: u64,
}

/// 进行中传输的实时指标。Key 为 history.id；进入 terminal 状态时被移除。
#[derive(Clone, Copy, Debug, Default)]
pub struct TransferMetrics {
    /// 平滑后的字节 / 秒。0 表示未收到足够样本。
    pub bytes_per_sec: f64,
    /// 剩余时间（秒）；速率为 0 或 total<=done 时为 None。
    pub eta_seconds: Option<f64>,
}

impl ShareEngine {
    /// 启动引擎：建 TCP listener（优先 9580，占用时回退随机端口）+ mDNS + VPN 单播发现 + 后台主任务。
    pub async fn start(
        identity: Arc<Identity>,
        display_name: String,
        model: Option<String>,
    ) -> Result<Self> {
        let listener = match TcpListener::bind(("0.0.0.0", DEFAULT_TCP_PORT)).await {
            Ok(l) => l,
            Err(_) => TcpListener::bind("0.0.0.0:0").await.context("bind")?,
        };
        let port = listener.local_addr()?.port();
        info!("ShareEngine listening on port {}", port);

        let mut discovery = discovery::start(identity.clone(), display_name.clone(), model.clone(), port)?;
        let mdns_devices_rx = discovery.devices_rx.clone();

        let (cmd_tx, cmd_rx) = mpsc::unbounded_channel::<UserCmd>();
        let (internal_tx, internal_rx) = mpsc::unbounded_channel::<InternalCmd>();
        // 启动即从 history.json load 进内存（重启后历史不丢）；用加载结果初始化
        // watch，订阅者拿到的第一帧就是磁盘历史而非空表。
        let history_store = HistoryStore::new();
        let initial_history = history_store.load();
        let (history_tx, history_rx) = watch::channel(initial_history.clone());
        let (pp_tx, pp_rx) = watch::channel(Vec::new());
        let (po_tx, po_rx) = watch::channel(Vec::new());
        let (tm_tx, tm_rx) = watch::channel(HashMap::<Uuid, TransferMetrics>::new());
        let (clip_tx, clip_rx) = watch::channel(Vec::<ClipboardEntry>::new());
        let (tp_tx, tp_rx) = watch::channel(SessionThroughput::default());
        let auto_accept = Arc::new(AtomicBool::new(load_auto_accept()));
        // 附加式开关 + 下载目录覆盖（全部默认安全值）。
        let engine_cfg = load_engine_config();
        let flags = EngineFlags::load();
        let save_dir = Arc::new(Mutex::new(engine_cfg.save_dir.clone()));
        // 启动即套用持久化的可见性：配置为隐藏则停止广告（不被发现），其余照常。
        if !engine_cfg.visible_on_lan {
            discovery.set_advertising(false);
        }
        let visible_on_lan = Arc::new(AtomicBool::new(engine_cfg.visible_on_lan));

        let vpn_discovery = vpn_discovery::start(
            identity.clone(),
            display_name.clone(),
            model.clone(),
            port,
            visible_on_lan.clone(),
        )
        .await;

        let initial_merged = vpn_discovery::merge_lan_and_vpn(
            &mdns_devices_rx.borrow(),
            &vpn_discovery.devices_rx.borrow(),
        );
        let (merged_devices_tx, devices_rx) = watch::channel(initial_merged);
        {
            let mut lan_rx = mdns_devices_rx;
            let mut vpn_rx = vpn_discovery.devices_rx.clone();
            tokio::spawn(async move {
                loop {
                    tokio::select! {
                        res = lan_rx.changed() => { if res.is_err() { break; } }
                        res = vpn_rx.changed() => { if res.is_err() { break; } }
                    }
                    let merged = vpn_discovery::merge_lan_and_vpn(&lan_rx.borrow(), &vpn_rx.borrow());
                    if merged_devices_tx.send(merged).is_err() {
                        break;
                    }
                }
            });
        }

        // 入站 accept 转发器
        let internal_tx_accept = internal_tx.clone();
        tokio::spawn(async move {
            while let Ok((stream, addr)) = listener.accept().await {
                if internal_tx_accept.send(InternalCmd::Incoming(stream, addr)).is_err() {
                    break;
                }
            }
        });

        // 主任务
        let trust_store = TrustStore::new()?;
        let state = State {
            identity: identity.clone(),
            display_name: display_name.clone(),
            model: model.clone(),
            trust_store: trust_store.clone(),
            history: initial_history,
            pending_pairings: Vec::new(),
            pending_offers: Vec::new(),
            contexts: HashMap::new(),
            history_tx,
            pp_tx,
            po_tx,
            tm_tx,
            transfer_metrics: HashMap::new(),
            clip_tx,
            clipboard: Vec::new(),
            tp_tx,
            throughput: SessionThroughput::default(),
            auto_accept: auto_accept.clone(),
            flags: flags.clone(),
            save_dir: save_dir.clone(),
            visible_on_lan: visible_on_lan.clone(),
            resume_store: ResumeStore::new(),
            history_store,
            internal_tx,
            seen_messages: HashMap::new(),
            discovery,
        };
        tokio::spawn(run_main_loop(state, cmd_rx, internal_rx));

        Ok(ShareEngine {
            identity,
            display_name,
            model,
            listen_port: port,
            trust_store,
            cmd_tx,
            devices_rx,
            history_rx,
            pending_pairings_rx: pp_rx,
            pending_offers_rx: po_rx,
            transfer_metrics_rx: tm_rx,
            clipboard_rx: clip_rx,
            throughput_rx: tp_rx,
            auto_accept,
            flags,
            save_dir,
            visible_on_lan,
            vpn_discovery,
        })
    }

    // ── VPN / 直连 IP 单播发现 API ─────────────────────────────────────────

    pub fn add_vpn_peer(&self, addr: impl AsRef<str>) -> bool {
        self.vpn_discovery.add_peer(addr.as_ref())
    }

    pub fn remove_vpn_peer(&self, addr: &str) -> bool {
        self.vpn_discovery.remove_peer(addr)
    }

    pub fn refresh_vpn_discovery(&self) {
        self.vpn_discovery.refresh();
    }

    pub fn vpn_addresses(&self) -> Vec<String> {
        vpn_discovery::active_vpn_ipv4_strings()
    }

    pub fn vpn_peers(&self) -> Vec<String> {
        self.vpn_discovery.saved_peers()
    }

    pub fn vpn_peers_rx(&self) -> watch::Receiver<Vec<String>> {
        self.vpn_discovery.saved_peers_rx.clone()
    }

    /// 查询某指纹是否已信任（供 CLI / TUI 决定是否自动接受 offer 用）。
    pub fn is_trusted(&self, fingerprint: &str) -> bool {
        self.trust_store.is_trusted(fingerprint)
    }

    /// 按指纹撤销信任并持久化（TUI `:revoke <fp>` / GUI 撤销按钮用）。
    /// 返回该指纹此前是否在信任列表中。
    pub fn revoke_trust(&self, fingerprint: &str) -> bool {
        let was_trusted = self.trust_store.is_trusted(fingerprint);
        self.trust_store.revoke(fingerprint);
        was_trusted
    }

    /// 当前「已信任设备自动接收」开关。
    pub fn auto_accept_from_trusted(&self) -> bool { self.auto_accept.load(Ordering::Relaxed) }
    /// 设置并持久化「已信任设备自动接收」。
    pub fn set_auto_accept(&self, value: bool) {
        self.auto_accept.store(value, Ordering::Relaxed);
        let _ = save_auto_accept(value);
    }

    // ── 附加式开关（全部默认安全值，持久化到 settings.json）──────────────

    /// 局域网可见（mDNS 广告）。true=正常广告；false=停止广告（不再被发现，
    /// 已建连接不强断）。变更经 UserCmd 下发到主任务驱动 discovery，并持久化。
    pub fn visible_on_lan(&self) -> bool { self.visible_on_lan.load(Ordering::Relaxed) }
    pub fn set_visible_on_lan(&self, value: bool) {
        self.visible_on_lan.store(value, Ordering::Relaxed);
        let _ = self.cmd_tx.send(UserCmd::SetAdvertising(value));
    }

    /// 仅信任设备可见：开=未知 fp 的 HELLO 直接关连接（不回 HELLO_ACK / 不弹配对）；
    /// 关=现状（未知走配对确认）。默认关。
    pub fn trusted_only(&self) -> bool { self.flags.trusted_only.load(Ordering::Relaxed) }
    pub fn set_trusted_only(&self, value: bool) {
        self.flags.trusted_only.store(value, Ordering::Relaxed);
        self.persist_flags();
    }

    /// 接收前必须验证对方指纹：开=禁用一切自动接受（offer 一律待确认）；关=允许
    /// 自动接受逻辑。默认开（更安全）。
    pub fn verify_before_receive(&self) -> bool { self.flags.verify_before_receive.load(Ordering::Relaxed) }
    pub fn set_verify_before_receive(&self, value: bool) {
        self.flags.verify_before_receive.store(value, Ordering::Relaxed);
        self.persist_flags();
    }

    /// 陌生设备自动接受（危险）：开=对未信任对端 offer 也自动接受。默认关。
    pub fn auto_accept_stranger(&self) -> bool { self.flags.auto_accept_stranger.load(Ordering::Relaxed) }
    pub fn set_auto_accept_stranger(&self, value: bool) {
        self.flags.auto_accept_stranger.store(value, Ordering::Relaxed);
        self.persist_flags();
    }

    /// 跨设备剪贴板同步：关=不发不收剪贴板。默认关（不主动同步，保护隐私）。
    pub fn clipboard_sync(&self) -> bool { self.flags.clipboard_sync.load(Ordering::Relaxed) }
    pub fn set_clipboard_sync(&self, value: bool) {
        self.flags.clipboard_sync.store(value, Ordering::Relaxed);
        self.persist_flags();
    }

    /// 陌生设备首次配对要求确认（TOFU）。始终开且不可关——关闭语义即"自动信任
    /// 陌生设备"，危险；保持锁定，仅作真状态展示。
    pub fn confirm_stranger(&self) -> bool { true }

    /// 下载根目录覆盖。None=按对端名派生（现状）。
    pub fn save_dir(&self) -> Option<PathBuf> { self.save_dir.lock().unwrap().clone() }
    /// 设置下载根目录并持久化。传入的目录下仍按对端名建子目录。None 恢复默认。
    pub fn set_save_dir(&self, dir: Option<PathBuf>) {
        *self.save_dir.lock().unwrap() = dir;
        self.persist_flags();
    }

    fn persist_flags(&self) {
        persist_engine_config(&self.flags, &self.save_dir, self.visible_on_lan.load(Ordering::Relaxed));
    }

    pub fn devices_rx(&self) -> watch::Receiver<Vec<Device>> { self.devices_rx.clone() }
    pub fn history_rx(&self) -> watch::Receiver<Vec<HistoryItem>> { self.history_rx.clone() }
    pub fn pending_pairings_rx(&self) -> watch::Receiver<Vec<PendingPairing>> { self.pending_pairings_rx.clone() }
    pub fn pending_offers_rx(&self) -> watch::Receiver<Vec<PendingFileOffer>> { self.pending_offers_rx.clone() }
    pub fn transfer_metrics_rx(&self) -> watch::Receiver<HashMap<Uuid, TransferMetrics>> { self.transfer_metrics_rx.clone() }
    pub fn clipboard_rx(&self) -> watch::Receiver<Vec<ClipboardEntry>> { self.clipboard_rx.clone() }
    pub fn throughput_rx(&self) -> watch::Receiver<SessionThroughput> { self.throughput_rx.clone() }

    pub fn request_pairing(&self, peer: Device) -> oneshot::Receiver<bool> {
        let (reply, result) = oneshot::channel();
        let _ = self.cmd_tx.send(UserCmd::Pair { peer, reply });
        result
    }

    pub fn send_text(&self, peer: Device, content: String) {
        let _ = self.cmd_tx.send(UserCmd::SendText { peer, content });
    }

    /// 显式推送剪贴板内容给对端（隐私上仅在用户点按时调用，不后台同步）。
    pub fn push_clipboard(&self, peer: Device, content: String, kind: String) {
        let _ = self.cmd_tx.send(UserCmd::PushClipboard { peer, content, kind });
    }

    pub fn send_file(&self, peer: Device, path: PathBuf) {
        let _ = self.cmd_tx.send(UserCmd::SendFile { peer, path });
    }

    /// 批量发送：每个路径独立 offer + 独立 history 条目，按顺序入队 SendFile。
    /// 当前每文件新建一条连接；后续可改协议层批量。
    pub fn send_files(&self, peer: Device, paths: Vec<PathBuf>) {
        for path in paths {
            let _ = self.cmd_tx.send(UserCmd::SendFile { peer: peer.clone(), path });
        }
    }

    pub fn respond_pairing(&self, id: Uuid, decision: PairingDecision) {
        let _ = self.cmd_tx.send(UserCmd::RespondPairing { id, decision });
    }

    pub fn respond_file_offer(&self, id: Uuid, accept: bool) {
        let _ = self.cmd_tx.send(UserCmd::RespondOffer { id, accept });
    }

    pub fn remove_history(&self, id: Uuid) {
        let _ = self.cmd_tx.send(UserCmd::RemoveHistory(id));
    }

    pub fn clear_history(&self) {
        let _ = self.cmd_tx.send(UserCmd::ClearHistory);
    }

    /// 主动取消进行中的传输（发送方 / 接收方都能调）。
    /// 见 protocol/messages.md §0x25 FILE_CANCEL。
    pub fn cancel_transfer(&self, history_id: Uuid) {
        let _ = self.cmd_tx.send(UserCmd::CancelTransfer { history_id });
    }

    /// 重发失败 / 取消的发送项。查 outgoing 失败项，源文件存在且可读时
    /// 调 send_file 走完整流程（新建独立 history 条目）。源失效时静默不动。
    pub fn retry_transfer(&self, history_id: Uuid) {
        let _ = self.cmd_tx.send(UserCmd::RetryTransfer { history_id });
    }
}

// ─── 命令枚举 ──────────────────────────────────────────────────────────

enum UserCmd {
    Pair { peer: Device, reply: oneshot::Sender<bool> },
    SendText { peer: Device, content: String },
    PushClipboard { peer: Device, content: String, kind: String },
    SendFile { peer: Device, path: PathBuf },
    RespondPairing { id: Uuid, decision: PairingDecision },
    RespondOffer { id: Uuid, accept: bool },
    /// 主动取消传输 — 查 ctx by history_id，发 FILE_CANCEL 给对端，关 ctx
    CancelTransfer { history_id: Uuid },
    /// 重发已失败 / 取消的发送项
    RetryTransfer { history_id: Uuid },
    RemoveHistory(Uuid),
    ClearHistory,
    /// 局域网可见开关 —— 在主任务里驱动 discovery 广告并持久化。
    SetAdvertising(bool),
}

enum InternalCmd {
    Incoming(tokio::net::TcpStream, std::net::SocketAddr),
    ConnEvent { ctx_id: Uuid, event: ConnEvent },
    /// 后台 sha256 task 算完，主循环继续建连。
    FileHashReady {
        history_id: Uuid,
        peer: Device,
        path: PathBuf,
        size: u64,
        name: String,
        sha256: Result<String, String>,
    },
    /// 接收侧 finish 校验完成。`ok` 表示 sha256 与 expected 一致。
    ReceiveHashVerified {
        ctx_id: Uuid,
        ok: bool,
    },
}

// ─── 主任务状态 ────────────────────────────────────────────────────────

struct State {
    identity: Arc<Identity>,
    display_name: String,
    model: Option<String>,
    trust_store: TrustStore,

    history: Vec<HistoryItem>,
    pending_pairings: Vec<PendingPairing>,
    pending_offers: Vec<PendingFileOffer>,
    contexts: HashMap<Uuid, ConnCtx>,

    history_tx: watch::Sender<Vec<HistoryItem>>,
    pp_tx: watch::Sender<Vec<PendingPairing>>,
    po_tx: watch::Sender<Vec<PendingFileOffer>>,
    tm_tx: watch::Sender<HashMap<Uuid, TransferMetrics>>,
    transfer_metrics: HashMap<Uuid, TransferMetrics>,
    clip_tx: watch::Sender<Vec<ClipboardEntry>>,
    clipboard: Vec<ClipboardEntry>,
    tp_tx: watch::Sender<SessionThroughput>,
    throughput: SessionThroughput,
    auto_accept: Arc<AtomicBool>,
    flags: EngineFlags,
    /// 下载根目录覆盖（与 engine 句柄共享）。
    save_dir: Arc<Mutex<Option<PathBuf>>>,
    /// 局域网可见（mDNS 广告）状态（与 engine 句柄共享，变更后驱动 discovery）。
    visible_on_lan: Arc<AtomicBool>,
    resume_store: ResumeStore,
    history_store: HistoryStore,
    internal_tx: mpsc::UnboundedSender<InternalCmd>,
    /// 重放去重：(peer_fp, message_id) → 首次见到的时刻。超 5 分钟窗口的条目惰性清除。
    seen_messages: HashMap<(String, String), Instant>,
    discovery: DiscoveryHandle,
}

impl State {
    /// 5 分钟窗口去重。返回 true 表示这是重放 / 重复（应丢弃）；false 表示首次见到。
    /// 顺带惰性清理过期条目，避免长会话无界增长。
    fn is_replay(&mut self, peer_fp: &str, message_id: &str) -> bool {
        let now = Instant::now();
        self.seen_messages.retain(|_, ts| now.duration_since(*ts) < REPLAY_WINDOW);
        let key = (peer_fp.to_string(), message_id.to_string());
        if let std::collections::hash_map::Entry::Vacant(e) = self.seen_messages.entry(key) {
            e.insert(now);
            false
        } else {
            true
        }
    }
}

struct ConnCtx {
    #[allow(dead_code)] // 保留备日志 / debug；构造时存但当前无读取者
    id: Uuid,
    connection: Connection,
    authenticated_fp: Option<String>,
    role: Role,
    state: ConnState,
    peer: Option<Device>,
    session_approved: bool,
    history_id: Option<Uuid>,
    transfer_id: Option<Uuid>,
    pending_offer_id: Option<Uuid>,

    // 文件
    source_path: Option<PathBuf>,
    save_path: Option<PathBuf>,
    expected_sha256: Option<String>,
    file_size: u64,
    sent_bytes: u64,
    received_bytes: u64,
    last_persisted_bytes: u64,
    file_input: Option<File>,
    file_output: Option<File>,

    // 速率窗口（chunk 触发；100ms 节流 + α=0.3 EMA）
    last_sample: Option<Instant>,
    last_sample_bytes: u64,
    ema_bytes_per_sec: f64,

    /// 连接建立时刻；用于握手超时（迟迟不发 HELLO 的半开连接会被回收）。
    created_at: Instant,
    /// 最近一次收到任何帧的时刻；用于空闲超时。
    last_activity: Instant,
}

enum Role {
    Server,
    Client { target: Box<Device>, payload: ClientPayload },
}

enum ClientPayload {
    Pair { reply: Option<oneshot::Sender<bool>> },
    Text(String),
    Clipboard { content: String, kind: String },
    // path 当前由 ConnCtx.source_path 持有；这里冗余但保留写法清晰
    File { #[allow(dead_code)] path: PathBuf, size: u64, sha256: String, name: String },
}

#[derive(Debug, Clone)]
#[allow(dead_code)]  // Closed 变体保留作未来终止态使用；当前 close_ctx 路径不显式赋
enum ConnState {
    AwaitingHello,
    AwaitingPairApproval(Uuid),  // pairing id
    AwaitingHelloAck,
    AwaitingFileAccept,
    SendingFile,
    Ready,
    ReceivingFile,
    Closed,
}

// ─── 主循环 ────────────────────────────────────────────────────────────

async fn run_main_loop(
    mut state: State,
    mut user_rx: mpsc::UnboundedReceiver<UserCmd>,
    mut internal_rx: mpsc::UnboundedReceiver<InternalCmd>,
) {
    let mut tp_tick = tokio::time::interval(Duration::from_secs(1));
    tp_tick.set_missed_tick_behavior(tokio::time::MissedTickBehavior::Skip);
    loop {
        tokio::select! {
            Some(cmd) = user_rx.recv() => handle_user_cmd(&mut state, cmd).await,
            Some(cmd) = internal_rx.recv() => handle_internal_cmd(&mut state, cmd).await,
            _ = tp_tick.tick() => {
                sample_throughput(&mut state);
                sweep_timeouts(&mut state).await;
            }
            else => break,
        }
    }
}

/// 每秒采样一次：把进行中传输的瞬时速率按方向汇总成一个时间桶，推入环形序列。
fn sample_throughput(state: &mut State) {
    let mut up = 0.0;
    let mut down = 0.0;
    for h in &state.history {
        if !matches!(h.status, TransferStatus::Transferring { .. }) { continue; }
        if let Some(m) = state.transfer_metrics.get(&h.id) {
            match h.direction {
                TransferDirection::Outgoing => up += m.bytes_per_sec,
                TransferDirection::Incoming => down += m.bytes_per_sec,
            }
        }
    }
    push_bucket(&mut state.throughput.up, up);
    push_bucket(&mut state.throughput.down, down);
    let _ = state.tp_tx.send(state.throughput.clone());
}

fn push_bucket(buf: &mut Vec<f64>, v: f64) {
    buf.push(v);
    if buf.len() > TP_BUCKETS {
        let excess = buf.len() - TP_BUCKETS;
        buf.drain(0..excess);
    }
}

/// 周期回收超时连接：
///
/// - 握手未完成（仍处于 AwaitingHello / AwaitingPairApproval / AwaitingHelloAck）超过
///   HANDSHAKE_TIMEOUT 的半开连接；
/// - 长时间无任何入站帧超过 IDLE_TIMEOUT 的连接（含 ReceivingFile：无新 FILE_CHUNK 即停滞）。
///
/// 仅 SendingFile 不受空闲超时影响（推流期间通常收不到帧，last_activity 不更新）。
async fn sweep_timeouts(state: &mut State) {
    let now = Instant::now();
    let mut to_close: Vec<Uuid> = Vec::new();
    for (id, ctx) in state.contexts.iter() {
        let handshaking = matches!(
            ctx.state,
            ConnState::AwaitingHello
                | ConnState::AwaitingPairApproval(_)
                | ConnState::AwaitingHelloAck
                | ConnState::AwaitingFileAccept
        );
        if handshaking && now.duration_since(ctx.created_at) > HANDSHAKE_TIMEOUT {
            to_close.push(*id);
            continue;
        }
        // SendingFile 推流期间通常收不到帧 → 豁免；ReceivingFile 每个 FILE_CHUNK 都刷新
        // last_activity，无新 chunk 即视为停滞，应回收（释放连接槽与文件句柄）。
        let sending = matches!(ctx.state, ConnState::SendingFile);
        if !sending && now.duration_since(ctx.last_activity) > IDLE_TIMEOUT {
            to_close.push(*id);
        }
    }
    for id in to_close {
        debug!("回收超时连接 ctx {}", id);
        close_ctx(state, id, Some("timeout".into())).await;
    }
}

async fn handle_user_cmd(state: &mut State, cmd: UserCmd) {
    match cmd {
        UserCmd::SendText { peer, content } => start_send_text(state, peer, content).await,
        UserCmd::Pair { peer, reply } => start_control_connection(state, peer, ClientPayload::Pair { reply: Some(reply) }),
        UserCmd::PushClipboard { peer, content, kind } => {
            if !content.is_empty() && state.flags.clipboard_sync.load(Ordering::Relaxed) {
                start_control_connection(state, peer, ClientPayload::Clipboard { content, kind });
            }
        }
        UserCmd::SendFile { peer, path } => start_send_file(state, peer, path).await,
        UserCmd::RespondPairing { id, decision } => respond_pairing(state, id, decision).await,
        UserCmd::RespondOffer { id, accept } => respond_offer(state, id, accept).await,
        UserCmd::CancelTransfer { history_id } => cancel_transfer(state, history_id).await,
        UserCmd::RetryTransfer { history_id } => retry_transfer(state, history_id).await,
        UserCmd::RemoveHistory(id) => {
            state.history.retain(|h| h.id != id);
            publish_history(state);
        }
        UserCmd::ClearHistory => {
            state.history.clear();
            publish_history(state);
        }
        UserCmd::SetAdvertising(enabled) => {
            state.discovery.set_advertising(enabled);
            state.visible_on_lan.store(enabled, Ordering::Relaxed);
            persist_engine_config(&state.flags, &state.save_dir, enabled);
        }
    }
}

/// 主动取消传输：找 history_id 对应的 ctx，发 FILE_CANCEL 给对端，关 ctx。
async fn cancel_transfer(state: &mut State, history_id: Uuid) {
    // 查 ctx
    let ctx_id = state.contexts.iter()
        .find(|(_, c)| c.history_id == Some(history_id))
        .map(|(id, _)| *id);
    let Some(ctx_id) = ctx_id else {
        // ctx 已结束（传输完毕 / 早关），只更新历史
        update_status(state, history_id, TransferStatus::Canceled);
        return;
    };

    // 接收态：关 file_output + 删半成品
    let (transfer_id, save_path, is_receiving, peer, expected_sha) = {
        let ctx = state.contexts.get_mut(&ctx_id).unwrap();
        let is_recv = matches!(ctx.state, ConnState::ReceivingFile);
        if is_recv {
            if let Some(mut out) = ctx.file_output.take() { let _ = out.flush().await; }
        }
        (ctx.transfer_id, ctx.save_path.clone(), is_recv, ctx.peer.clone(), ctx.expected_sha256.clone())
    };
    if is_receiving {
        if let (Some(peer), Some(sha)) = (&peer, &expected_sha) {
            clear_resume_record(state, peer, sha);
        }
        if let Some(path) = &save_path {
            let _ = tokio::fs::remove_file(path).await;
        }
    }

    // 发 FILE_CANCEL（whole transfer, index=null）
    if let Some(tid) = transfer_id {
        let cancel = FileCancelMessage {
            transfer_id: tid.to_string(),
            index: None,
            reason: "user_canceled".into(),
        };
        let body = serde_json::to_vec(&cancel).unwrap_or_default();
        if let Some(ctx) = state.contexts.get(&ctx_id) {
            let _ = ctx.connection.send_and_flush(msg_type::FILE_CANCEL, body).await;
        }
    }

    update_status(state, history_id, TransferStatus::Canceled);
    close_ctx(state, ctx_id, None).await;
}

async fn handle_internal_cmd(state: &mut State, cmd: InternalCmd) {
    match cmd {
        InternalCmd::Incoming(stream, addr) => {
            // 连接上限：超过即直接丢弃新连接（drop stream 关闭），防半开 DoS 耗尽句柄。
            if state.contexts.len() >= MAX_CONNECTIONS {
                warn!("达到连接上限 {}，拒绝来自 {} 的新连接", MAX_CONNECTIONS, addr);
                drop(stream);
                return;
            }
            let conn = Connection::from_stream(stream, addr, state.identity.clone());
            let ctx_id = Uuid::new_v4();
            spawn_event_forwarder(&state.internal_tx, ctx_id, conn.events_rx.clone());
            state.contexts.insert(ctx_id, ConnCtx::new_server(ctx_id, conn));
        }
        InternalCmd::ConnEvent { ctx_id, event } => match event {
            ConnEvent::Ready { fingerprint } => on_ready(state, ctx_id, fingerprint).await,
            ConnEvent::Frame { msg_type, body } => on_frame(state, ctx_id, msg_type, body).await,
            ConnEvent::Closed(reason) => close_ctx(state, ctx_id, reason).await,
        }
        InternalCmd::FileHashReady { history_id, peer, path, size, name, sha256 } => {
            on_file_hash_ready(state, history_id, peer, path, size, name, sha256).await
        }
        InternalCmd::ReceiveHashVerified { ctx_id, ok } => {
            on_receive_hash_verified(state, ctx_id, ok).await
        }
    }
}

// ─── 出方 ─────────────────────────────────────────────────────────────

async fn start_send_text(state: &mut State, peer: Device, content: String) {
    let item = HistoryItem::new(peer.clone(), TransferDirection::Outgoing,
        HistoryKind::Text(content.clone()), TransferStatus::Pending);
    state.history.insert(0, item.clone());
    publish_history(state);

    let Some(host) = peer.host.clone() else {
        update_status(state, item.id, TransferStatus::Failed("无可用 IP".into()));
        return;
    };
    let conn = Connection::connect(host, peer.port, state.identity.clone(), peer.fingerprint.clone());
    let ctx_id = Uuid::new_v4();
    spawn_event_forwarder(&state.internal_tx, ctx_id, conn.events_rx.clone());

    let mut ctx = ConnCtx::new_client(ctx_id, conn,
        Role::Client { target: Box::new(peer), payload: ClientPayload::Text(content) },
        ConnState::AwaitingHelloAck);
    ctx.history_id = Some(item.id);
    state.contexts.insert(ctx_id, ctx);
}

fn start_control_connection(state: &mut State, peer: Device, payload: ClientPayload) {
    let Some(host) = peer.host.clone() else { return };
    let conn = Connection::connect(host, peer.port, state.identity.clone(), peer.fingerprint.clone());
    let ctx_id = Uuid::new_v4();
    spawn_event_forwarder(&state.internal_tx, ctx_id, conn.events_rx.clone());
    let ctx = ConnCtx::new_client(ctx_id, conn,
        Role::Client { target: Box::new(peer), payload },
        ConnState::AwaitingHelloAck);
    state.contexts.insert(ctx_id, ctx);
}

/// 重发已失败 / 取消的发送项。查 outgoing 失败项，源文件路径仍可读时
/// 调 start_send_file 走完整流程（新建独立 history 条目）；源失效时静默不动。
async fn retry_transfer(state: &mut State, history_id: Uuid) {
    let Some(item) = state.history.iter().find(|h| h.id == history_id).cloned() else { return };
    if item.direction != TransferDirection::Outgoing { return; }
    let (peer, path) = match &item.kind {
        HistoryKind::File { name: _, size: _, path: Some(p) } => (item.peer.clone(), p.clone()),
        _ => return,
    };
    // 路径仍可读？
    if tokio::fs::metadata(&path).await.is_err() { return; }
    start_send_file(state, peer, path).await;
}

async fn start_send_file(state: &mut State, peer: Device, path: PathBuf) {
    let metadata = match tokio::fs::metadata(&path).await {
        Ok(m) => m,
        Err(e) => {
            warn!("open file failed: {}", e);
            return;
        }
    };
    let size = metadata.len();
    let name = path.file_name().and_then(|n| n.to_str())
        .unwrap_or("file").to_string();

    let item = HistoryItem::new(peer.clone(), TransferDirection::Outgoing,
        HistoryKind::File { name: name.clone(), size, path: Some(path.clone()) },
        TransferStatus::Pending);
    state.history.insert(0, item.clone());
    publish_history(state);

    // 后台算 sha256，算完通过 InternalCmd::FileHashReady 回主循环建连。
    // 这样大文件（几 GiB）哈希期间主循环仍能处理别的 UserCmd / InternalCmd。
    let history_id = item.id;
    let tx = state.internal_tx.clone();
    let path_for_task = path.clone();
    let peer_for_task = peer.clone();
    let name_for_task = name.clone();
    tokio::spawn(async move {
        let sha = compute_sha256_async(&path_for_task).await
            .map_err(|e| format!("hash: {}", e));
        let _ = tx.send(InternalCmd::FileHashReady {
            history_id,
            peer: peer_for_task,
            path: path_for_task,
            size,
            name: name_for_task,
            sha256: sha,
        });
    });
}

/// 后台 sha256 task 完成后由主循环继续：建连接 + 进 AwaitingHelloAck。
async fn on_file_hash_ready(
    state: &mut State,
    history_id: Uuid,
    peer: Device,
    path: PathBuf,
    size: u64,
    name: String,
    sha256: Result<String, String>,
) {
    let sha = match sha256 {
        Ok(s) => s,
        Err(e) => {
            update_status(state, history_id, TransferStatus::Failed(e));
            return;
        }
    };
    let Some(host) = peer.host.clone() else {
        update_status(state, history_id, TransferStatus::Failed("无可用 IP".into()));
        return;
    };
    let conn = Connection::connect(host, peer.port, state.identity.clone(), peer.fingerprint.clone());
    let ctx_id = Uuid::new_v4();
    spawn_event_forwarder(&state.internal_tx, ctx_id, conn.events_rx.clone());

    let mut ctx = ConnCtx::new_client(ctx_id, conn,
        Role::Client { target: Box::new(peer), payload: ClientPayload::File {
            path: path.clone(), size, sha256: sha, name,
        }},
        ConnState::AwaitingHelloAck);
    ctx.history_id = Some(history_id);
    ctx.transfer_id = Some(Uuid::new_v4());
    ctx.file_size = size;
    ctx.source_path = Some(path);
    state.contexts.insert(ctx_id, ctx);
    update_status(state, history_id, TransferStatus::WaitingApproval);
}

// ─── 配对决定 / 文件 offer 决定 ───────────────────────────────────────

async fn respond_pairing(state: &mut State, req_id: Uuid, decision: PairingDecision) {
    let req = match state.pending_pairings.iter().position(|p| p.id == req_id) {
        Some(i) => state.pending_pairings.remove(i),
        None => return,
    };
    let fp = req.peer.fingerprint.clone();
    state.pending_pairings.retain(|p| p.peer.fingerprint != fp);
    let _ = state.pp_tx.send(state.pending_pairings.clone());

    let matching: Vec<(Uuid, Device)> = state.contexts.iter().filter_map(|(id, c)| {
        if let ConnState::AwaitingPairApproval(pid) = &c.state {
            let same_fp = c.peer.as_ref().map(|p| p.fingerprint == fp).unwrap_or(false);
            if *pid == req_id || same_fp {
                return Some((*id, c.peer.clone().unwrap_or_else(|| req.peer.clone())));
            }
        }
        None
    }).collect();
    if matching.is_empty() { return; }

    match decision {
        PairingDecision::Reject => {
            for (ctx_id, _) in matching {
                close_ctx(state, ctx_id, None).await;
            }
        }
        PairingDecision::AllowOnce => {
            for (ctx_id, peer) in matching {
                if let Some(c) = state.contexts.get_mut(&ctx_id) { c.session_approved = true; }
                send_ack_and_ready(state, ctx_id, peer).await;
            }
        }
        PairingDecision::Trust => {
            state.trust_store.trust(&fp, &req.peer.name);
            for (ctx_id, peer) in matching {
                if let Some(c) = state.contexts.get_mut(&ctx_id) { c.session_approved = true; }
                send_ack_and_ready(state, ctx_id, peer).await;
            }
        }
    }
}

async fn respond_offer(state: &mut State, offer_id: Uuid, accept: bool) {
    let offer = match state.pending_offers.iter().position(|o| o.id == offer_id) {
        Some(i) => state.pending_offers.remove(i),
        None => return,
    };
    let _ = state.po_tx.send(state.pending_offers.clone());

    let ctx_id = state.contexts.iter()
        .find_map(|(id, c)| if c.pending_offer_id == Some(offer_id) { Some(*id) } else { None });
    let Some(ctx_id) = ctx_id else { return };

    if !accept {
        if let Some(ctx) = state.contexts.get(&ctx_id) {
            let body = serde_json::to_vec(&FileRejectMessage {
                transfer_id: offer.id.to_string(), index: 0,
                reason: "user_declined".into(),
            }).unwrap_or_default();
            let _ = ctx.connection.send_and_flush(msg_type::FILE_REJECT, body).await;
        }
        close_ctx(state, ctx_id, None).await;
        return;
    }

    // 准备保存路径 + 打开 file handle。下载根目录优先用用户覆盖，其次按现状派生。
    let save_dir = resolve_save_dir(state, &offer.peer);
    let _ = tokio::fs::create_dir_all(&save_dir).await;
    let save_path = unique_file_path(&save_dir, &offer.file_name);
    let file_out = match OpenOptions::new().create(true).write(true).truncate(true).open(&save_path).await {
        Ok(f) => f,
        Err(e) => {
            warn!("open save file failed: {}", e);
            close_ctx(state, ctx_id, None).await;
            return;
        }
    };

    // 创建 history item
    let item = HistoryItem::new(offer.peer.clone(), TransferDirection::Incoming,
        HistoryKind::File { name: offer.file_name.clone(), size: offer.file_size, path: Some(save_path.clone()) },
        TransferStatus::Transferring { done: 0, total: offer.file_size });
    state.history.insert(0, item.clone());
    publish_history(state);

    if let Some(ctx) = state.contexts.get_mut(&ctx_id) {
        ctx.file_output = Some(file_out);
        ctx.save_path = Some(save_path);
        ctx.file_size = offer.file_size;
        ctx.received_bytes = 0;
        ctx.last_persisted_bytes = 0;
        ctx.expected_sha256 = Some(offer.sha256);
        ctx.transfer_id = Some(offer.id);
        ctx.pending_offer_id = None;
        ctx.state = ConnState::ReceivingFile;
        ctx.history_id = Some(item.id);

        let body = serde_json::to_vec(&FileAcceptMessage {
            transfer_id: offer.id.to_string(), index: 0, resume_offset: 0,
        }).unwrap_or_default();
        let _ = ctx.connection.send(msg_type::FILE_ACCEPT, body);
    }
    if offer.file_size == 0 {
        finish_receive(state, ctx_id).await;
    }
}

// ─── 连接事件处理 ────────────────────────────────────────────────────

async fn on_ready(state: &mut State, ctx_id: Uuid, fingerprint: String) {
    // 出方：连上后立即发 HELLO；入方：等对方 HELLO 即可
    let Some(ctx) = state.contexts.get_mut(&ctx_id) else { return };
    ctx.authenticated_fp = Some(fingerprint);
    if matches!(ctx.role, Role::Client { .. }) {
        let hello = HelloMessage {
            id: state.identity.id.clone(),
            name: state.display_name.clone(),
            os: "linux".into(),
            model: state.model.clone(),
            fp: state.identity.fingerprint.clone(),
            protocol_versions: vec![1],
        };
        let body = serde_json::to_vec(&hello).unwrap_or_default();
        let _ = ctx.connection.send(msg_type::HELLO, body);
    }
}

async fn on_frame(state: &mut State, ctx_id: Uuid, msg_type: u8, body: Vec<u8>) {
    let ctx_state = {
        let Some(ctx) = state.contexts.get_mut(&ctx_id) else { return };
        ctx.last_activity = Instant::now();   // 任意入站帧都刷新活跃时间（含 PING）
        ctx.state.clone()
    };

    match (ctx_state, msg_type) {
        (ConnState::AwaitingHello, msg_type::HELLO) => server_recv_hello(state, ctx_id, body).await,
        (ConnState::AwaitingHelloAck, msg_type::HELLO_ACK) => client_recv_ack(state, ctx_id, body).await,
        (ConnState::AwaitingFileAccept, msg_type::FILE_ACCEPT) => client_start_send_file(state, ctx_id, body).await,
        (ConnState::AwaitingFileAccept, msg_type::FILE_REJECT) => {
            let reason = serde_json::from_slice::<FileRejectMessage>(&body)
                .map(|m| m.reason).unwrap_or_else(|_| "rejected".into());
            if let Some(ctx) = state.contexts.get(&ctx_id) {
                if let Some(h) = ctx.history_id { update_status(state, h, TransferStatus::Failed(format!("对方拒收: {}", reason))); }
            }
            close_ctx(state, ctx_id, None).await;
        }
        (ConnState::SendingFile, msg_type::FILE_COMPLETE) => {
            if let Some(ctx) = state.contexts.get(&ctx_id) {
                if let Some(h) = ctx.history_id { update_status(state, h, TransferStatus::Completed); }
            }
            close_ctx(state, ctx_id, None).await;
        }
        (ConnState::Ready, msg_type::TEXT) => handle_received_text(state, ctx_id, body).await,
        (ConnState::Ready, msg_type::CLIPBOARD) => handle_received_clipboard(state, ctx_id, body).await,
        (ConnState::Ready, msg_type::FILE_OFFER) => handle_received_offer(state, ctx_id, body).await,
        (ConnState::ReceivingFile, msg_type::FILE_CHUNK) => handle_received_chunk(state, ctx_id, body).await,
        (_, msg_type::FILE_CANCEL) => handle_file_cancel(state, ctx_id).await,
        (_, msg_type::PING) => {
            if let Some(ctx) = state.contexts.get(&ctx_id) {
                let _ = ctx.connection.send(msg_type::PONG, b"{}".to_vec());
            }
        }
        (_, msg_type::PONG) => {}
        (_, other) if !msg_type::is_known(other) => {
            // 未识别 type：按 transport.md 丢弃该帧、继续读下一帧，不关连接（前向兼容）。
            debug!("ignoring unknown msg type {} on ctx {}", other, ctx_id);
        }
        _ => {
            debug!("unexpected msg type {} in state of ctx {}", msg_type, ctx_id);
            close_ctx(state, ctx_id, None).await;
        }
    }
}

async fn handle_file_cancel(state: &mut State, ctx_id: Uuid) {
    let (history_id, save_path, peer, expected_sha, is_receiving) = {
        let Some(ctx) = state.contexts.get_mut(&ctx_id) else { return };
        let is_receiving = matches!(ctx.state, ConnState::ReceivingFile);
        if is_receiving {
            if let Some(mut out) = ctx.file_output.take() {
                let _ = out.flush().await;
            }
        }
        (
            ctx.history_id,
            ctx.save_path.clone(),
            ctx.peer.clone(),
            ctx.expected_sha256.clone(),
            is_receiving,
        )
    };

    if is_receiving {
        if let (Some(peer), Some(sha)) = (&peer, &expected_sha) {
            clear_resume_record(state, peer, sha);
        }
        if let Some(path) = &save_path {
            let _ = tokio::fs::remove_file(path).await;
        }
    }
    if let Some(h) = history_id {
        update_status(state, h, TransferStatus::Canceled);
    }
    close_ctx(state, ctx_id, None).await;
}

async fn server_recv_hello(state: &mut State, ctx_id: Uuid, body: Vec<u8>) {
    let hello: HelloMessage = match serde_json::from_slice(&body) {
        Ok(h) => h, Err(_) => { close_ctx(state, ctx_id, None).await; return; }
    };
    if !hello.protocol_versions.contains(&1) { close_ctx(state, ctx_id, None).await; return; }
    let authenticated = state.contexts.get(&ctx_id).and_then(|ctx| ctx.authenticated_fp.as_deref());
    if !is_valid_fingerprint(&hello.fp) || authenticated != Some(hello.fp.as_str()) {
        warn!("拒绝身份未通过验证的 HELLO");
        close_ctx(state, ctx_id, None).await;
        return;
    }
    let os = DeviceOS::parse(&hello.os).unwrap_or(DeviceOS::Linux);
    let peer = Device {
        id: hello.id, name: hello.name, os, model: hello.model,
        fingerprint: hello.fp, port: 0, protocol_version: 1, host: None, via_vpn: false,
    };
    if let Some(ctx) = state.contexts.get_mut(&ctx_id) { ctx.peer = Some(peer.clone()); }

    if state.trust_store.is_trusted(&peer.fingerprint) {
        state.trust_store.touch(&peer.fingerprint);
        send_ack_and_ready(state, ctx_id, peer).await;
    } else if state.flags.trusted_only.load(Ordering::Relaxed) {
        // 仅信任设备可见：未知 fp 不回 HELLO_ACK、不弹配对，直接关连接
        // （security.md「仅信任设备可见」）。默认关，开启才生效。
        debug!("trusted-only: 拒绝未知设备 {} 的 HELLO", peer.fingerprint);
        close_ctx(state, ctx_id, None).await;
    } else {
        if let Some(existing) = state.pending_pairings.iter().find(|p| p.peer.fingerprint == peer.fingerprint) {
            let eid = existing.id;
            if let Some(ctx) = state.contexts.get_mut(&ctx_id) {
                ctx.state = ConnState::AwaitingPairApproval(eid);
            }
        } else {
            let req = PendingPairing { id: Uuid::new_v4(), peer: peer.clone() };
            if let Some(ctx) = state.contexts.get_mut(&ctx_id) {
                ctx.state = ConnState::AwaitingPairApproval(req.id);
            }
            state.pending_pairings.push(req);
            let _ = state.pp_tx.send(state.pending_pairings.clone());
        }
    }
}

async fn send_ack_and_ready(state: &mut State, ctx_id: Uuid, peer: Device) {
    let ack = HelloAckMessage {
        id: state.identity.id.clone(),
        name: state.display_name.clone(),
        os: "linux".into(),
        model: state.model.clone(),
        fp: state.identity.fingerprint.clone(),
        protocol_versions: vec![1],
        selected_version: 1,
        pairing_remembered: Some(state.trust_store.is_trusted(&peer.fingerprint)),
    };
    let body = serde_json::to_vec(&ack).unwrap_or_default();
    if let Some(ctx) = state.contexts.get_mut(&ctx_id) {
        let _ = ctx.connection.send(msg_type::HELLO_ACK, body);
        ctx.state = ConnState::Ready;
        ctx.peer = Some(peer);
    }
}

async fn client_recv_ack(state: &mut State, ctx_id: Uuid, body: Vec<u8>) {
    let ack: HelloAckMessage = match serde_json::from_slice(&body) {
        Ok(a) => a, Err(_) => { close_ctx(state, ctx_id, None).await; return; }
    };
    let target_fp_payload = {
        let Some(ctx) = state.contexts.get(&ctx_id) else { return };
        match &ctx.role {
            Role::Client { target, payload } => Some(((**target).clone(), payload_summary(payload))),
            _ => None,
        }
    };
    let Some((target, payload_sum)) = target_fp_payload else { return };
    let authenticated = state.contexts.get(&ctx_id).and_then(|ctx| ctx.authenticated_fp.as_deref());
    if authenticated != Some(ack.fp.as_str()) || ack.fp != target.fingerprint || ack.selected_version != 1 {
        close_ctx(state, ctx_id, None).await;
        return;
    }

    if let Some(ctx) = state.contexts.get_mut(&ctx_id) { ctx.peer = Some(target.clone()); }
    let remembered = ack.pairing_remembered == Some(true)
        && state.trust_store.trust(&ack.fp, &target.name);

    match payload_sum {
        PayloadSummary::Pair => {
            if let Some(ctx) = state.contexts.get_mut(&ctx_id) {
                if let Role::Client { payload: ClientPayload::Pair { reply }, .. } = &mut ctx.role {
                    if let Some(reply) = reply.take() { let _ = reply.send(remembered); }
                }
            }
            close_ctx(state, ctx_id, None).await;
        }
        PayloadSummary::Text(content) => {
            let msg = TextMessage {
                id: Uuid::new_v4().to_string(),
                content, ts: now_secs(),
            };
            let body = serde_json::to_vec(&msg).unwrap_or_default();
            let history_id = state.contexts.get(&ctx_id).and_then(|c| c.history_id);
            if let Some(ctx) = state.contexts.get(&ctx_id) {
                if let Err(e) = ctx.connection.send_and_flush(msg_type::TEXT, body).await {
                    close_ctx(state, ctx_id, Some(e.to_string())).await;
                    return;
                }
            }
            if let Some(h) = history_id { update_status(state, h, TransferStatus::Completed); }
            close_ctx(state, ctx_id, None).await;
        }
        PayloadSummary::Clipboard { content, kind } => {
            let msg = ClipboardMessage {
                id: Uuid::new_v4().to_string(),
                content, kind, ts: now_secs(),
            };
            let body = serde_json::to_vec(&msg).unwrap_or_default();
            if let Some(ctx) = state.contexts.get(&ctx_id) {
                let _ = ctx.connection.send_and_flush(msg_type::CLIPBOARD, body).await;
            }
            close_ctx(state, ctx_id, None).await;
        }
        PayloadSummary::File { name, size, sha256 } => {
            let tid = state.contexts.get(&ctx_id).and_then(|c| c.transfer_id)
                .unwrap_or_else(Uuid::new_v4);
            if let Some(ctx) = state.contexts.get_mut(&ctx_id) { ctx.transfer_id = Some(tid); }
            let offer = FileOfferMessage {
                transfer_id: tid.to_string(),
                files: vec![FileMeta { index: 0, name, size, sha256 }],
            };
            let body = serde_json::to_vec(&offer).unwrap_or_default();
            if let Some(ctx) = state.contexts.get_mut(&ctx_id) {
                let _ = ctx.connection.send(msg_type::FILE_OFFER, body);
                ctx.state = ConnState::AwaitingFileAccept;
            }
        }
    }
}

enum PayloadSummary {
    Pair,
    Text(String),
    Clipboard { content: String, kind: String },
    File { name: String, size: u64, sha256: String },
}
fn payload_summary(p: &ClientPayload) -> PayloadSummary {
    match p {
        ClientPayload::Pair { .. } => PayloadSummary::Pair,
        ClientPayload::Text(s) => PayloadSummary::Text(s.clone()),
        ClientPayload::Clipboard { content, kind } => PayloadSummary::Clipboard {
            content: content.clone(), kind: kind.clone(),
        },
        ClientPayload::File { name, size, sha256, .. } => PayloadSummary::File {
            name: name.clone(), size: *size, sha256: sha256.clone(),
        },
    }
}

async fn client_start_send_file(state: &mut State, ctx_id: Uuid, accept_body: Vec<u8>) {
    let (path, file_size, transfer_id, history_id) = {
        let Some(ctx) = state.contexts.get(&ctx_id) else { return };
        (ctx.source_path.clone(), ctx.file_size, ctx.transfer_id, ctx.history_id)
    };
    let Some(path) = path else { return };
    let Some(transfer_id) = transfer_id else { return };
    let accept: FileAcceptMessage = match serde_json::from_slice(&accept_body) {
        Ok(a) => a,
        Err(e) => {
            if let Some(h) = history_id {
                update_status(state, h, TransferStatus::Failed(format!("FILE_ACCEPT 解码失败: {}", e)));
            }
            close_ctx(state, ctx_id, None).await;
            return;
        }
    };
    let accept_transfer_id = Uuid::parse_str(&accept.transfer_id).ok();
    if accept.index != 0 || accept_transfer_id != Some(transfer_id) {
        if let Some(h) = history_id {
            update_status(state, h, TransferStatus::Failed("FILE_ACCEPT transfer_id 不匹配".into()));
        }
        close_ctx(state, ctx_id, None).await;
        return;
    }
    let resume_offset = accept.resume_offset.min(file_size);
    match File::open(&path).await {
        Ok(mut f) => {
            if resume_offset > 0 {
                if let Err(e) = f.seek(SeekFrom::Start(resume_offset)).await {
                    if let Some(h) = history_id {
                        update_status(state, h, TransferStatus::Failed(e.to_string()));
                    }
                    close_ctx(state, ctx_id, None).await;
                    return;
                }
                info!("resume send from offset={}/{}", resume_offset, file_size);
            }
            if let Some(ctx) = state.contexts.get_mut(&ctx_id) {
                ctx.file_input = Some(f);
                ctx.sent_bytes = resume_offset;
                ctx.state = ConnState::SendingFile;
                if let Some(h) = ctx.history_id {
                    let size = ctx.file_size;
                    update_status(state, h, TransferStatus::Transferring { done: resume_offset, total: size });
                }
            }
            stream_chunks(state, ctx_id).await;
        }
        Err(e) => {
            if let Some(ctx) = state.contexts.get(&ctx_id) {
                if let Some(h) = ctx.history_id { update_status(state, h, TransferStatus::Failed(e.to_string())); }
            }
            close_ctx(state, ctx_id, None).await;
        }
    }
}

async fn stream_chunks(state: &mut State, ctx_id: Uuid) {
    // 从 ctx 拿出 file_input + transfer_id + file_size + connection 的 clone
    let (mut input, transfer_id, file_size, conn_clone, mut offset) = {
        let Some(ctx) = state.contexts.get_mut(&ctx_id) else { return };
        let Some(f) = ctx.file_input.take() else { return };
        let Some(tid) = ctx.transfer_id else { return };
        (f, tid, ctx.file_size, ctx.connection.clone(), ctx.sent_bytes)
    };

    let mut buf = vec![0u8; CHUNK_SIZE];

    while offset < file_size {
        let to_read = ((file_size - offset) as usize).min(CHUNK_SIZE);
        let n = match input.read(&mut buf[..to_read]).await {
            Ok(0) => break,
            Ok(n) => n,
            Err(e) => {
                if let Some(ctx) = state.contexts.get(&ctx_id) {
                    if let Some(h) = ctx.history_id { update_status(state, h, TransferStatus::Failed(e.to_string())); }
                }
                close_ctx(state, ctx_id, None).await;
                return;
            }
        };
        let header = FileChunkHeader { transfer_id, index: 0, offset };
        let body = encode_file_chunk(&header, &buf[..n]);
        if conn_clone.send(msg_type::FILE_CHUNK, body).is_err() {
            close_ctx(state, ctx_id, None).await;
            return;
        }
        offset += n as u64;
        if let Some(ctx) = state.contexts.get_mut(&ctx_id) {
            ctx.sent_bytes = offset;
        }
        record_progress(state, ctx_id, offset, file_size);
        if let Some(h) = state.contexts.get(&ctx_id).and_then(|c| c.history_id) {
            update_status(state, h, TransferStatus::Transferring { done: offset, total: file_size });
        }
    }
}

async fn handle_received_text(state: &mut State, ctx_id: Uuid, body: Vec<u8>) {
    let text: TextMessage = match serde_json::from_slice(&body) {
        Ok(t) => t, Err(_) => return,
    };
    let peer = state.contexts.get(&ctx_id).and_then(|c| c.peer.clone());
    let Some(peer) = peer else { return };
    // 5 分钟窗口去重：重放 / 重复 TEXT 不再入历史。
    if state.is_replay(&peer.fingerprint, &text.id) {
        debug!("丢弃重放 TEXT id={} from {}", text.id, peer.fingerprint);
        return;
    }
    state.history.insert(0, HistoryItem::new(peer, TransferDirection::Incoming,
        HistoryKind::Text(text.content), TransferStatus::Completed));
    publish_history(state);
}

async fn handle_received_clipboard(state: &mut State, ctx_id: Uuid, body: Vec<u8>) {
    // 剪贴板同步关闭时不接收（默认关）。
    if !state.flags.clipboard_sync.load(Ordering::Relaxed) {
        return;
    }
    let msg: ClipboardMessage = match serde_json::from_slice(&body) {
        Ok(m) => m, Err(_) => return,
    };
    if msg.content.is_empty() { return; }
    let peer = state.contexts.get(&ctx_id).and_then(|c| c.peer.clone());
    let Some(peer) = peer else { return };
    let entry = ClipboardEntry {
        id: Uuid::new_v4(),
        peer_name: peer.name,
        content: msg.content,
        kind: msg.kind,
        received_at_ms: now_ms(),
    };
    state.clipboard.insert(0, entry);
    // 上限 50 条，超出丢最旧
    state.clipboard.truncate(50);
    let _ = state.clip_tx.send(state.clipboard.clone());
}

async fn handle_received_offer(state: &mut State, ctx_id: Uuid, body: Vec<u8>) {
    let offer: FileOfferMessage = match serde_json::from_slice(&body) {
        Ok(o) => o, Err(_) => return,
    };
    // 文件数上限：超过 spec 上限直接关连接，避免海量 index 触发放大的 FILE_REJECT 与内存压力。
    if offer.files.len() > MAX_OFFER_FILES {
        warn!("FILE_OFFER 文件数 {} 超上限 {}，关闭连接", offer.files.len(), MAX_OFFER_FILES);
        close_ctx(state, ctx_id, None).await;
        return;
    }
    let Some(first) = offer.files.first() else { return };
    let meta = first.clone();
    let Ok(tid) = Uuid::parse_str(&offer.transfer_id) else { return };
    let peer = state.contexts.get(&ctx_id).and_then(|c| c.peer.clone());
    let Some(peer) = peer else { return };

    // 5 分钟窗口去重：重放 / 重复 FILE_OFFER（transfer_id 即 message id）直接丢弃。
    if state.is_replay(&peer.fingerprint, &offer.transfer_id) {
        debug!("丢弃重放 FILE_OFFER transfer_id={} from {}", offer.transfer_id, peer.fingerprint);
        return;
    }

    // 当前接收 ctx 为单文件流：仅处理 index 0，对多文件 offer 的其余 index 立即逐个
    // 发 FILE_REJECT，避免发送端无限等待未被应答的文件。
    if offer.files.len() > 1 {
        if let Some(ctx) = state.contexts.get(&ctx_id) {
            for extra in offer.files.iter().skip(1) {
                let body = serde_json::to_vec(&FileRejectMessage {
                    transfer_id: offer.transfer_id.clone(),
                    index: extra.index,
                    reason: "multi_file_unsupported".into(),
                }).unwrap_or_default();
                let _ = ctx.connection.send(msg_type::FILE_REJECT, body);
            }
        }
        warn!("FILE_OFFER 含 {} 个文件，仅接收第一个，其余已拒绝", offer.files.len());
    }

    let trusted = state.trust_store.is_trusted(&peer.fingerprint);
    let session_approved = state.contexts.get(&ctx_id).map(|c| c.session_approved).unwrap_or(false);

    let verify = state.flags.verify_before_receive.load(Ordering::Relaxed);
    let auto_trusted = state.auto_accept.load(Ordering::Relaxed);
    let auto_stranger = state.flags.auto_accept_stranger.load(Ordering::Relaxed);
    let may_auto = session_approved || (!verify && if trusted { auto_trusted } else { auto_stranger });
    if may_auto && trusted {
        if let Some(record) = valid_resume_record(state, &peer, &meta).await {
            if start_auto_resume_receive(state, ctx_id, &peer, tid, &meta, record).await {
                return;
            }
            clear_resume_record(state, &peer, &meta.sha256);
        }
    }

    let pending = PendingFileOffer {
        id: tid, peer, file_name: sanitize_received_name(&meta.name),
        file_size: meta.size, sha256: meta.sha256.clone(),
    };
    if let Some(ctx) = state.contexts.get_mut(&ctx_id) {
        ctx.pending_offer_id = Some(tid);
    }
    state.pending_offers.push(pending);
    if may_auto {
        respond_offer(state, tid, true).await;
    } else {
        let _ = state.po_tx.send(state.pending_offers.clone());
    }
}

async fn valid_resume_record(state: &mut State, peer: &Device, meta: &FileMeta) -> Option<ResumeRecord> {
    let record = state.resume_store.find(&peer.fingerprint, &meta.sha256)?;
    let invalid = record.file_size != meta.size
        || record.sha256 != meta.sha256
        || record.peer_fingerprint != peer.fingerprint
        || record.bytes_done == 0
        || record.bytes_done >= meta.size;
    if invalid {
        clear_resume_record(state, peer, &meta.sha256);
        return None;
    }
    let valid_file = tokio::fs::metadata(&record.saved_path)
        .await
        .map(|m| m.is_file() && m.len() >= record.bytes_done)
        .unwrap_or(false);
    if !valid_file {
        clear_resume_record(state, peer, &meta.sha256);
        return None;
    }
    Some(record)
}

async fn start_auto_resume_receive(
    state: &mut State,
    ctx_id: Uuid,
    peer: &Device,
    transfer_id: Uuid,
    meta: &FileMeta,
    record: ResumeRecord,
) -> bool {
    let mut file_out = match OpenOptions::new().write(true).open(&record.saved_path).await {
        Ok(f) => f,
        Err(e) => {
            warn!("auto-resume open failed: {}", e);
            return false;
        }
    };
    if let Err(e) = file_out.set_len(record.bytes_done).await {
        warn!("auto-resume truncate failed: {}", e);
        return false;
    }
    if let Err(e) = file_out.seek(SeekFrom::Start(record.bytes_done)).await {
        warn!("auto-resume seek failed: {}", e);
        return false;
    }

    let item = HistoryItem::new(peer.clone(), TransferDirection::Incoming,
        HistoryKind::File { name: meta.name.clone(), size: meta.size, path: Some(record.saved_path.clone()) },
        TransferStatus::Transferring { done: record.bytes_done, total: meta.size });
    state.history.insert(0, item.clone());
    publish_history(state);

    if let Some(ctx) = state.contexts.get_mut(&ctx_id) {
        ctx.file_output = Some(file_out);
        ctx.save_path = Some(record.saved_path.clone());
        ctx.file_size = meta.size;
        ctx.expected_sha256 = Some(meta.sha256.clone());
        ctx.transfer_id = Some(transfer_id);
        ctx.pending_offer_id = None;
        ctx.received_bytes = record.bytes_done;
        ctx.last_persisted_bytes = record.bytes_done;
        ctx.state = ConnState::ReceivingFile;
        ctx.history_id = Some(item.id);

        let body = serde_json::to_vec(&FileAcceptMessage {
            transfer_id: transfer_id.to_string(), index: 0, resume_offset: record.bytes_done,
        }).unwrap_or_default();
        if ctx.connection.send(msg_type::FILE_ACCEPT, body).is_err() {
            let hid = ctx.history_id;
            if let Some(h) = hid {
                update_status(state, h, TransferStatus::Failed("发送 FILE_ACCEPT 失败".into()));
            }
            close_ctx(state, ctx_id, None).await;
        }
        info!("auto-resume receive {} from {}/{}", meta.name, record.bytes_done, meta.size);
    }
    true
}

async fn handle_received_chunk(state: &mut State, ctx_id: Uuid, body: Vec<u8>) {
    let Some((header, data)) = decode_file_chunk(&body) else { return };
    let mut completed = false;
    let mut h_for_update: Option<Uuid> = None;
    let mut total = 0u64;
    let mut received = 0u64;
    let mut should_persist = false;

    if let Some(ctx) = state.contexts.get_mut(&ctx_id) {
        if ctx.transfer_id != Some(header.transfer_id)
            || header.index != 0
            || header.offset != ctx.received_bytes
            || ctx.received_bytes.saturating_add(data.len() as u64) > ctx.file_size {
            let hid = ctx.history_id;
            if let Some(h) = hid { update_status(state, h, TransferStatus::Failed("FILE_CHUNK offset 不匹配".into())); }
            close_ctx(state, ctx_id, None).await;
            return;
        }
        if let Some(out) = ctx.file_output.as_mut() {
            if let Err(e) = out.write_all(data).await {
                let hid = ctx.history_id;
                // NLL 自然在 hid 取值后结束 ctx 借用；无需显式 drop
                if let Some(h) = hid { update_status(state, h, TransferStatus::Failed(e.to_string())); }
                close_ctx(state, ctx_id, None).await;
                return;
            }
        }
        ctx.received_bytes += data.len() as u64;
        received = ctx.received_bytes;
        total = ctx.file_size;
        h_for_update = ctx.history_id;
        should_persist = ctx.received_bytes < ctx.file_size
            && ctx.received_bytes.saturating_sub(ctx.last_persisted_bytes) >= RESUME_PERSIST_INTERVAL;
        if ctx.received_bytes >= ctx.file_size { completed = true; }
    }
    if let Some(h) = h_for_update {
        record_progress(state, ctx_id, received, total);
        update_status(state, h, TransferStatus::Transferring { done: received, total });
    }
    if should_persist {
        persist_resume_record(state, ctx_id);
    }

    if completed {
        // 校验 + 发 COMPLETE + 关
        finish_receive(state, ctx_id).await;
    }
}

async fn finish_receive(state: &mut State, ctx_id: Uuid) {
    let (save_path, expected) = {
        let Some(ctx) = state.contexts.get_mut(&ctx_id) else { return };
        if let Some(mut out) = ctx.file_output.take() { let _ = out.flush().await; }
        (ctx.save_path.clone(), ctx.expected_sha256.clone())
    };

    // 大文件 sha256 校验拆到后台 task，避免阻塞主循环（与发送侧 FileHashReady 同理）
    if let (Some(path), Some(expected)) = (save_path, expected) {
        let tx = state.internal_tx.clone();
        tokio::spawn(async move {
            let actual = compute_sha256_async(&path).await.unwrap_or_default();
            let ok = actual == expected;
            let _ = tx.send(InternalCmd::ReceiveHashVerified { ctx_id, ok });
        });
    } else {
        // 无 expected hash（应该不会发生），直接当成功
        let _ = state.internal_tx.send(InternalCmd::ReceiveHashVerified { ctx_id, ok: true });
    }
}

/// 收到 ReceiveHashVerified 后：发 FILE_COMPLETE / 标记历史 / 关 ctx。
async fn on_receive_hash_verified(state: &mut State, ctx_id: Uuid, ok: bool) {
    let (save_path, transfer_id, history_id, peer, expected_sha) = {
        let Some(ctx) = state.contexts.get(&ctx_id) else { return };
        (ctx.save_path.clone(), ctx.transfer_id, ctx.history_id, ctx.peer.clone(), ctx.expected_sha256.clone())
    };

    if !ok {
        if let Some(h) = history_id {
            update_status(state, h, TransferStatus::Failed("校验失败".into()));
        }
        if let (Some(peer), Some(sha)) = (&peer, &expected_sha) {
            clear_resume_record(state, peer, sha);
        }
        if let Some(path) = save_path {
            let _ = tokio::fs::remove_file(&path).await;
        }
        close_ctx(state, ctx_id, None).await;
        return;
    }

    if let Some(tid) = transfer_id {
        let complete = FileCompleteMessage { transfer_id: tid.to_string(), index: 0 };
        let body = serde_json::to_vec(&complete).unwrap_or_default();
        if let Some(ctx) = state.contexts.get(&ctx_id) {
            let _ = ctx.connection.send_and_flush(msg_type::FILE_COMPLETE, body).await;
        }
    }
    if let Some(h) = history_id { update_status(state, h, TransferStatus::Completed); }
    if let (Some(peer), Some(sha)) = (&peer, &expected_sha) {
        clear_resume_record(state, peer, sha);
    }
    close_ctx(state, ctx_id, None).await;
}

async fn close_ctx(state: &mut State, ctx_id: Uuid, reason: Option<String>) {
    let Some(mut ctx) = state.contexts.remove(&ctx_id) else { return };
    let ctx_state = ctx.state.clone();
    if let ConnState::AwaitingPairApproval(pid) = &ctx_state {
        let still_waiting = state.contexts.values().any(|c| matches!(&c.state, ConnState::AwaitingPairApproval(other) if other == pid));
        if !still_waiting {
            state.pending_pairings.retain(|p| p.id != *pid);
            let _ = state.pp_tx.send(state.pending_pairings.clone());
        }
    }
    if let Some(oid) = ctx.pending_offer_id {
        state.pending_offers.retain(|o| o.id != oid);
        let _ = state.po_tx.send(state.pending_offers.clone());
    }
    if matches!(ctx_state, ConnState::ReceivingFile)
        && ctx.file_output.is_some()
        && ctx.received_bytes < ctx.file_size {
        if let Some(out) = ctx.file_output.as_mut() {
            let _ = out.flush().await;
        }
        if ctx.received_bytes > ctx.last_persisted_bytes {
            persist_resume_record_from_ctx(state, &ctx);
        }
        if let Some(h) = ctx.history_id {
            if !history_is_terminal(state, h) {
                update_status(state, h, TransferStatus::Failed("连接中断 · 等待续传".into()));
            }
        }
    } else if matches!(ctx_state, ConnState::SendingFile) && ctx.sent_bytes < ctx.file_size {
        if let Some(h) = ctx.history_id {
            if !history_is_terminal(state, h) {
                update_status(state, h, TransferStatus::Failed("连接中断".into()));
            }
        }
    }
    if let Some(h) = ctx.history_id {
        if !history_is_terminal(state, h) {
            update_status(state, h, TransferStatus::Failed(reason.clone().unwrap_or_else(|| "连接已关闭".into())));
        }
    }
    ctx.connection.close();
    if let Some(r) = reason { debug!("ctx {} closed: {}", ctx_id, r); }
}

fn persist_resume_record(state: &mut State, ctx_id: Uuid) {
    let Some(record) = state.contexts.get(&ctx_id).and_then(resume_record_from_ctx) else { return };
    let bytes_done = record.bytes_done;
    match state.resume_store.upsert(record) {
        Ok(()) => {
            if let Some(ctx) = state.contexts.get_mut(&ctx_id) {
                ctx.last_persisted_bytes = bytes_done;
            }
        }
        Err(e) => warn!("resume persist failed: {}", e),
    }
}

fn persist_resume_record_from_ctx(state: &mut State, ctx: &ConnCtx) {
    let Some(record) = resume_record_from_ctx(ctx) else { return };
    if let Err(e) = state.resume_store.upsert(record) {
        warn!("resume persist failed: {}", e);
    }
}

fn resume_record_from_ctx(ctx: &ConnCtx) -> Option<ResumeRecord> {
    if ctx.received_bytes == 0 || ctx.received_bytes >= ctx.file_size {
        return None;
    }
    let peer = ctx.peer.as_ref()?;
    let transfer_id = ctx.transfer_id?;
    let expected = ctx.expected_sha256.as_ref()?;
    let saved_path = ctx.save_path.as_ref()?;
    let file_name = saved_path
        .file_name()
        .and_then(|n| n.to_str())
        .unwrap_or("file")
        .to_string();
    Some(ResumeRecord {
        peer_fingerprint: peer.fingerprint.clone(),
        transfer_id: transfer_id.to_string(),
        file_name,
        file_size: ctx.file_size,
        sha256: expected.clone(),
        saved_path: saved_path.clone(),
        bytes_done: ctx.received_bytes,
        updated_at_ms: now_ms(),
    })
}

fn clear_resume_record(state: &mut State, peer: &Device, sha256: &str) {
    if let Err(e) = state.resume_store.clear(&peer.fingerprint, sha256) {
        warn!("resume clear failed: {}", e);
    }
}

fn history_is_terminal(state: &State, history_id: Uuid) -> bool {
    state.history.iter().any(|h| {
        h.id == history_id && matches!(
            h.status,
            TransferStatus::Completed | TransferStatus::Failed(_) | TransferStatus::Canceled
        )
    })
}

/// 历史变更后统一出口：截断到上限 → 推 watch → 持久化到 history.json。
/// 所有改动 `state.history` 的地方都应走这里，保证 UI 与磁盘一致。
fn publish_history(state: &mut State) {
    // 上限保护：最新在前（insert(0,..)），超出截断最旧。
    if state.history.len() > HISTORY_LIMIT {
        state.history.truncate(HISTORY_LIMIT);
    }
    let _ = state.history_tx.send(state.history.clone());
    if let Err(e) = state.history_store.save(&state.history) {
        warn!("history persist failed: {}", e);
    }
}

fn update_status(state: &mut State, history_id: Uuid, status: TransferStatus) {
    let terminal = matches!(
        status,
        TransferStatus::Completed | TransferStatus::Failed(_) | TransferStatus::Canceled
    );
    for it in state.history.iter_mut() {
        if it.id == history_id { it.status = status; break; }
    }
    // 状态更新（含 Transferring 进度推进、终态）都随之持久化，
    // 让磁盘历史与内存一致；不把进行中态写死成完成。
    publish_history(state);
    // 终态：清掉对应速率条目，UI 上 speed/ETA 立即消失。
    if terminal && state.transfer_metrics.remove(&history_id).is_some() {
        let _ = state.tm_tx.send(state.transfer_metrics.clone());
    }
}

/// ctx 累计字节变化时调一下，刷新 EMA bytes/sec + ETA 写入 state.transfer_metrics。
/// 节流：相邻样本至少 100ms；α=0.3 指数平滑。
fn record_progress(state: &mut State, ctx_id: Uuid, current_bytes: u64, total_bytes: u64) {
    let Some(ctx) = state.contexts.get_mut(&ctx_id) else { return };
    let Some(hid) = ctx.history_id else { return };
    let now = Instant::now();
    if let Some(prev) = ctx.last_sample {
        let dt = now.duration_since(prev).as_secs_f64();
        if dt < 0.1 { return; } // 100ms 节流
        if current_bytes >= ctx.last_sample_bytes && dt > 0.0 {
            let inst = (current_bytes - ctx.last_sample_bytes) as f64 / dt;
            ctx.ema_bytes_per_sec = if ctx.ema_bytes_per_sec == 0.0 {
                inst
            } else {
                0.3 * inst + 0.7 * ctx.ema_bytes_per_sec
            };
        }
    }
    ctx.last_sample = Some(now);
    ctx.last_sample_bytes = current_bytes;

    let bps = ctx.ema_bytes_per_sec;
    let eta = if bps > 1.0 && total_bytes > current_bytes {
        Some((total_bytes - current_bytes) as f64 / bps)
    } else {
        None
    };
    state.transfer_metrics.insert(hid, TransferMetrics { bytes_per_sec: bps, eta_seconds: eta });
    let _ = state.tm_tx.send(state.transfer_metrics.clone());
}

// ─── 辅助：事件转发 / sha256 / 路径 ───────────────────────────────────

fn spawn_event_forwarder(
    internal_tx: &mpsc::UnboundedSender<InternalCmd>,
    ctx_id: Uuid,
    events_rx: async_channel::Receiver<ConnEvent>,
) {
    let tx = internal_tx.clone();
    tokio::spawn(async move {
        while let Ok(ev) = events_rx.recv().await {
            if tx.send(InternalCmd::ConnEvent { ctx_id, event: ev }).is_err() { break; }
        }
    });
}

async fn compute_sha256_async(path: &PathBuf) -> Result<String> {
    let mut f = File::open(path).await?;
    let mut hasher = Sha256::new();
    let mut buf = vec![0u8; 1024 * 1024];
    loop {
        let n = f.read(&mut buf).await?;
        if n == 0 { break; }
        hasher.update(&buf[..n]);
    }
    Ok(hex::encode(hasher.finalize()))
}

/// 接收文件落盘目录：有用户覆盖（set_save_dir）则在其下按对端名建子目录；
/// 否则保持现状（~/Downloads/MeshDrop/<peer>）。
fn resolve_save_dir(state: &State, peer: &Device) -> PathBuf {
    // 对端可控的 name 作目录分量也可能含 `..` / 分隔符 → 净化，防保存目录整体逃逸到根目录外。
    let name = sanitize_received_name(if peer.name.is_empty() { &peer.id } else { &peer.name });
    if let Some(base) = state.save_dir.lock().unwrap().clone() {
        return base.join(&name);
    }
    default_save_dir(peer)
}

fn default_save_dir(peer: &Device) -> PathBuf {
    let base = dirs::download_dir()
        .or_else(dirs::home_dir)
        .unwrap_or_else(|| PathBuf::from("/tmp"));
    let name = sanitize_received_name(if peer.name.is_empty() { &peer.id } else { &peer.name });
    base.join("MeshDrop").join(&name)
}

/// 把对端可控的文件名收敛成安全的单段文件名：取最后一段（按 `/`、`\` 切分），剔除控制
/// 字符，拒绝 `.`/`..`/空（回退 `file-<uuid>`）。messages.md:84 要求 name 不含路径分隔符；
/// 此处兜底防止 `..` / 绝对路径把接收文件写到下载目录之外（路径穿越）。
fn sanitize_received_name(raw: &str) -> String {
    let last = raw.rsplit(['/', '\\']).next().unwrap_or("").trim().trim_matches('\u{0}');
    let cleaned: String = last.chars().filter(|c| !c.is_control()).collect();
    if cleaned.is_empty() || cleaned == "." || cleaned == ".." {
        format!("file-{}", Uuid::new_v4())
    } else {
        cleaned
    }
}

fn unique_file_path(dir: &Path, file_name: &str) -> PathBuf {
    // defense-in-depth：即便上游已净化，落盘汇聚点再兜底一次，确保任何写入都落在 dir 内。
    let safe = sanitize_received_name(file_name);
    let file_name = safe.as_str();
    let mut candidate = dir.join(file_name);
    if !candidate.exists() { return candidate; }
    let (stem, ext) = match file_name.rsplit_once('.') {
        Some((s, e)) => (s.to_string(), Some(e.to_string())),
        None => (file_name.to_string(), None),
    };
    let mut n = 1;
    loop {
        let name = match &ext {
            Some(e) => format!("{} ({}).{}", stem, n, e),
            None => format!("{} ({})", stem, n),
        };
        candidate = dir.join(name);
        if !candidate.exists() { return candidate; }
        n += 1;
    }
}

fn now_secs() -> i64 {
    use std::time::{SystemTime, UNIX_EPOCH};
    SystemTime::now().duration_since(UNIX_EPOCH)
        .map(|d| d.as_secs() as i64).unwrap_or(0)
}

fn now_ms() -> u64 {
    use std::time::{SystemTime, UNIX_EPOCH};
    SystemTime::now().duration_since(UNIX_EPOCH)
        .map(|d| d.as_millis() as u64).unwrap_or(0)
}

// ─── 设置持久化（自动接收开关）────────────────────────────────────────

fn auto_accept_path() -> Option<PathBuf> {
    dirs::data_local_dir().map(|d| d.join("MeshDrop").join("auto_accept"))
}

fn load_auto_accept() -> bool {
    auto_accept_path()
        .and_then(|p| std::fs::read_to_string(p).ok())
        .map(|s| s.trim() == "1")
        .unwrap_or(true)
}

fn save_auto_accept(value: bool) -> std::io::Result<()> {
    if let Some(p) = auto_accept_path() {
        if let Some(dir) = p.parent() { std::fs::create_dir_all(dir)?; }
        std::fs::write(p, if value { "1" } else { "0" })?;
    }
    Ok(())
}

// ─── 设置持久化（附加式开关 + 下载目录）────────────────────────────────
//
// settings.json 与 trust.json / history.json 同目录。全部字段 serde 默认值即安全值，
// 缺字段（旧文件 / 首次启动）不改变现有默认收发 / 配对行为。

#[derive(serde::Serialize, serde::Deserialize)]
#[serde(default)]
struct EngineConfig {
    /// 仅信任设备可见：未知 fp 直接关连接（不回 HELLO_ACK）。默认 false=现状。
    trusted_only: bool,
    /// 陌生设备 offer 自动接受（危险）。默认 false。
    auto_accept_stranger: bool,
    /// 接收前逐次确认文件。
    verify_before_receive: bool,
    /// 跨设备剪贴板同步：关=不发不收剪贴板。默认 false（不主动同步，保护隐私）。
    clipboard_sync: bool,
    /// 局域网可见（mDNS 广告）。默认 true=正常广告（现状）。
    visible_on_lan: bool,
    /// 下载根目录覆盖。None=按对端名派生（现状）。
    save_dir: Option<PathBuf>,
}

impl Default for EngineConfig {
    fn default() -> Self {
        Self {
            trusted_only: false,
            auto_accept_stranger: false,
            verify_before_receive: false,
            clipboard_sync: false,
            visible_on_lan: true,
            save_dir: None,
        }
    }
}

fn engine_config_path() -> Option<PathBuf> {
    dirs::data_local_dir().map(|d| d.join("MeshDrop").join("settings.json"))
}

fn load_engine_config() -> EngineConfig {
    engine_config_path()
        .and_then(|p| std::fs::read(p).ok())
        .and_then(|data| serde_json::from_slice(&data).ok())
        .unwrap_or_default()
}

fn save_engine_config(cfg: &EngineConfig) -> std::io::Result<()> {
    if let Some(p) = engine_config_path() {
        if let Some(dir) = p.parent() { std::fs::create_dir_all(dir)?; }
        let data = serde_json::to_vec_pretty(cfg)
            .map_err(|e| std::io::Error::new(std::io::ErrorKind::InvalidData, e))?;
        let tmp = p.with_extension("json.tmp");
        std::fs::write(&tmp, data)?;
        std::fs::rename(tmp, &p)?;
    }
    Ok(())
}

/// 从当前 flags + save_dir 读出整份配置并整表覆盖写。
fn persist_engine_config(flags: &EngineFlags, save_dir: &Arc<Mutex<Option<PathBuf>>>, visible_on_lan: bool) {
    let cfg = EngineConfig {
        trusted_only: flags.trusted_only.load(Ordering::Relaxed),
        auto_accept_stranger: flags.auto_accept_stranger.load(Ordering::Relaxed),
        verify_before_receive: flags.verify_before_receive.load(Ordering::Relaxed),
        clipboard_sync: flags.clipboard_sync.load(Ordering::Relaxed),
        visible_on_lan,
        save_dir: save_dir.lock().unwrap().clone(),
    };
    if let Err(e) = save_engine_config(&cfg) {
        warn!("settings persist failed: {}", e);
    }
}

// ─── ConnCtx 构造 ─────────────────────────────────────────────────────

impl ConnCtx {
    fn new_server(id: Uuid, connection: Connection) -> Self {
        let now = Instant::now();
        Self {
            id, connection, authenticated_fp: None,
            role: Role::Server,
            state: ConnState::AwaitingHello,
            peer: None, session_approved: false, history_id: None, transfer_id: None, pending_offer_id: None,
            source_path: None, save_path: None, expected_sha256: None,
            file_size: 0, sent_bytes: 0, received_bytes: 0, last_persisted_bytes: 0,
            file_input: None, file_output: None,
            last_sample: None, last_sample_bytes: 0, ema_bytes_per_sec: 0.0,
            created_at: now, last_activity: now,
        }
    }
    fn new_client(id: Uuid, connection: Connection, role: Role, state: ConnState) -> Self {
        let now = Instant::now();
        Self {
            id, connection, authenticated_fp: None, role, state,
            peer: None, session_approved: false, history_id: None, transfer_id: None, pending_offer_id: None,
            source_path: None, save_path: None, expected_sha256: None,
            file_size: 0, sent_bytes: 0, received_bytes: 0, last_persisted_bytes: 0,
            file_input: None, file_output: None,
            last_sample: None, last_sample_bytes: 0, ema_bytes_per_sec: 0.0,
            created_at: now, last_activity: now,
        }
    }
}

#[cfg(test)]
mod tests {
    use super::{is_valid_fingerprint, sanitize_received_name, unique_file_path};

    #[test]
    fn fingerprint_accepts_32_lowercase_hex() {
        assert!(is_valid_fingerprint("00112233445566778899aabbccddeeff"));
    }

    #[test]
    fn sanitize_received_name_strips_path_components() {
        assert_eq!(sanitize_received_name("report.pdf"), "report.pdf");
        assert_eq!(sanitize_received_name("../../etc/passwd"), "passwd");
        assert_eq!(sanitize_received_name("/home/user/.bashrc"), ".bashrc");
        assert_eq!(sanitize_received_name("a\\b\\c.txt"), "c.txt");
        assert!(sanitize_received_name("..").starts_with("file-"));
        assert!(sanitize_received_name(".").starts_with("file-"));
        assert!(sanitize_received_name("").starts_with("file-"));
        assert!(sanitize_received_name("/").starts_with("file-"));
    }

    #[test]
    fn unique_file_path_contains_traversal() {
        let dir = std::env::temp_dir();
        for evil in ["/etc/passwd", "../../../../etc/passwd", "..", "/", "a/b/c"] {
            let p = unique_file_path(&dir, evil);
            // 净化后无路径分隔符 → 父目录必须正好是 dir，绝不逃逸。
            assert_eq!(p.parent(), Some(dir.as_path()), "{:?} escaped {:?}", p, dir);
        }
    }

    #[test]
    fn fingerprint_rejects_bad_length_case_and_chars() {
        assert!(!is_valid_fingerprint(""));
        assert!(!is_valid_fingerprint("00112233")); // 太短
        assert!(!is_valid_fingerprint("00112233445566778899AABBCCDDEEFF")); // 大写
        assert!(!is_valid_fingerprint("00112233445566778899aabbccddeegg")); // 非 hex
        assert!(!is_valid_fingerprint("00112233445566778899aabbccddeeff0")); // 33 位
    }
}
