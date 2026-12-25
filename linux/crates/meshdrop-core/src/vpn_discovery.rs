//! 跨平台 VPN / 直连 IP 单播发现（Tailscale / WireGuard / ZeroTier / OpenVPN）。
//!
//! mDNS 组播无法穿透 L3 TUN 隧道接口，因此本模块提供互操作的 UDP 单播探测与应答：
//! - 默认 TCP/TLS 端口：`9580`（占用时回退 `0`）
//! - UDP 单播发现端口：`9581`（占用时不致命，仍保留出站探测 socket）
//! - 请求报文：以 `"MDSD1?"` 开头的 UDP 数据报
//! - 应答报文（当 `visible_on_lan` 为 true 时回复给发送端）：
//!   `{"m":"MDSD1!","v":1,"id":"<32hex>","name":"<displayName>","os":"linux","model":"<model>","fp":"<32hex>","port":<tcpPort>}`

use crate::device::{Device, DeviceOS};
use crate::identity::Identity;
use crate::paths;
use log::{debug, info, warn};
use serde::{Deserialize, Serialize};
use std::collections::{HashMap, HashSet};
use std::net::{IpAddr, Ipv4Addr, SocketAddr, ToSocketAddrs};
use std::path::PathBuf;
use std::sync::atomic::{AtomicBool, Ordering};
use std::sync::{Arc, Mutex};
use std::time::{Duration, Instant};
use tokio::net::UdpSocket;
use tokio::sync::{mpsc, watch};

pub const DEFAULT_TCP_PORT: u16 = 9580;
pub const DISCOVERY_UDP_PORT: u16 = 9581;
pub const PROBE_MAGIC: &[u8] = b"MDSD1?";
pub const REPLY_MAGIC: &str = "MDSD1!";
pub const MIN_SUBNET_PREFIX_LEN: u8 = 22;

const PROBE_INTERVAL: Duration = Duration::from_secs(20);
const SWEEP_INTERVAL: Duration = Duration::from_secs(10);
const PEER_TTL: Duration = Duration::from_secs(65);
const LEARNED_PEER_TTL: Duration = Duration::from_secs(300);
const REVERSE_PROBE_COOLDOWN: Duration = Duration::from_secs(10);
const MAX_LEARNED_PEERS: usize = 64;

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct DiscoveryBeacon {
    pub m: String,
    pub v: u8,
    pub id: String,
    pub name: String,
    pub os: String,
    #[serde(skip_serializing_if = "Option::is_none")]
    pub model: Option<String>,
    pub fp: String,
    pub port: u16,
}

#[derive(Debug, Clone)]
pub struct VpnSubnet {
    pub addr: Ipv4Addr,
    pub prefix_len: u8,
}

fn is_valid_hex32(s: &str) -> bool {
    s.len() == 32 && s.bytes().all(|b| matches!(b, b'0'..=b'9' | b'a'..=b'f'))
}

/// 排除回环、链路本地、未指定、广播以及代理 Fake-IP (`198.18.0.0/15`)。
pub fn is_usable_vpn_ipv4(ip: Ipv4Addr) -> bool {
    if ip.is_loopback() || ip.is_unspecified() || ip.is_broadcast() || ip.is_multicast() {
        return false;
    }
    let b = ip.octets();
    if b[0] == 169 && b[1] == 254 {
        return false;
    }
    // 排除 Clash / Sing-box Fake-IP 段 198.18.0.0/15
    if b[0] == 198 && (b[1] == 18 || b[1] == 19) {
        return false;
    }
    true
}

pub fn is_cgnat_ipv4(ip: Ipv4Addr) -> bool {
    let b = ip.octets();
    b[0] == 100 && (b[1] & 0b1100_0000) == 64
}

pub fn is_rfc1918_ipv4(ip: Ipv4Addr) -> bool {
    let b = ip.octets();
    b[0] == 10
        || (b[0] == 172 && (16..=31).contains(&b[1]))
        || (b[0] == 192 && b[1] == 168)
}

pub fn is_scannable_private_or_cgnat_ipv4(ip: Ipv4Addr) -> bool {
    is_usable_vpn_ipv4(ip) && (is_rfc1918_ipv4(ip) || is_cgnat_ipv4(ip))
}

fn local_usable_ipv4s() -> HashSet<Ipv4Addr> {
    let Ok(ifaces) = if_addrs::get_if_addrs() else {
        return HashSet::new();
    };
    let mut set = HashSet::new();
    for iface in ifaces {
        if iface.is_loopback() {
            continue;
        }
        if let if_addrs::IfAddr::V4(v4) = iface.addr {
            if is_usable_vpn_ipv4(v4.ip) {
                set.insert(v4.ip);
            }
        }
    }
    set
}

fn looks_like_excluded_virtual_if(name_lower: &str) -> bool {
    const EXCLUDED_PREFIXES: &[&str] = &[
        "lo", "docker", "br-", "veth", "virbr", "vmnet", "vboxnet", "clash", "singbox", "mihomo",
    ];
    EXCLUDED_PREFIXES.iter().any(|p| name_lower.starts_with(p))
}

fn looks_like_vpn_if(name_lower: &str) -> bool {
    const VPN_PREFIXES: &[&str] = &[
        "tun",
        "tap",
        "wg",
        "tailscale",
        "zt",
        "ppp",
        "utun",
        "nebula",
        "netbird",
        "zerotier",
        "nordlynx",
        "proton",
    ];
    VPN_PREFIXES.iter().any(|p| name_lower.starts_with(p))
}

/// 检测本机活跃的 VPN / 隧道 IPv4 接口地址及掩码长度。
pub fn detect_vpn_interfaces() -> Vec<VpnSubnet> {
    let Ok(ifaces) = if_addrs::get_if_addrs() else {
        return Vec::new();
    };
    let mut out = Vec::new();
    let mut seen = HashSet::new();
    for iface in ifaces {
        if iface.is_loopback() {
            continue;
        }
        let name_lower = iface.name.to_ascii_lowercase();
        if looks_like_excluded_virtual_if(&name_lower) {
            continue;
        }
        let if_addrs::IfAddr::V4(v4) = iface.addr else {
            continue;
        };
        if !is_usable_vpn_ipv4(v4.ip) {
            continue;
        }
        if looks_like_vpn_if(&name_lower) || is_cgnat_ipv4(v4.ip) {
            if seen.insert(v4.ip) {
                let prefix_len = u32::from(v4.netmask).leading_ones() as u8;
                out.push(VpnSubnet {
                    addr: v4.ip,
                    prefix_len,
                });
            }
        }
    }
    out.sort_by_key(|s| s.addr.octets());
    out
}

/// 返回本机当前活跃 VPN IPv4 列表（字符串形式，供 UI 与 Web Gateway 展示）。
pub fn active_vpn_ipv4_strings() -> Vec<String> {
    detect_vpn_interfaces()
        .into_iter()
        .map(|s| s.addr.to_string())
        .collect()
}

/// 规范化用户输入的 VPN / 跨网段对端地址或子网（如 `"100.64.0.8"`、`"192.168.50.0/24"`、`"192.168.50.*"`、`"192.168.50.10-50"`、`"peer.tailnet.ts.net"`）。
pub fn normalize_peer_entry(raw: &str) -> Option<String> {
    let mut s = raw.trim();
    if s.is_empty() {
        return None;
    }
    let lower = s.to_ascii_lowercase();
    let mut had_scheme = false;
    for prefix in ["meshdrop://", "https://", "http://", "tcp://", "udp://"] {
        if lower.starts_with(prefix) {
            s = &s[prefix.len()..];
            had_scheme = true;
            break;
        }
    }
    s = s.trim();
    if s.is_empty() || s.chars().any(|c| c.is_whitespace() || c.is_control()) {
        return None;
    }

    // 1. CIDR 子网（如 192.168.50.0/24，限定私有/CGNAT 网段且前缀 22..=32）
    if !had_scheme {
        if let Some((ip_part, prefix_part)) = s.split_once('/') {
            if let Ok(ip) = ip_part.trim().parse::<Ipv4Addr>() {
                let prefix_len = prefix_part.trim().parse::<u8>().ok()?;
                if !(MIN_SUBNET_PREFIX_LEN..=32).contains(&prefix_len)
                    || !is_scannable_private_or_cgnat_ipv4(ip)
                {
                    return None;
                }
                if prefix_len == 32 {
                    return Some(ip.to_string());
                }
                let mask = !0u32 << (32 - prefix_len);
                let net_ip = Ipv4Addr::from(u32::from(ip) & mask);
                if !is_scannable_private_or_cgnat_ipv4(net_ip) {
                    return None;
                }
                return Some(format!("{}/{}", net_ip, prefix_len));
            }
        }
    }

    if let Some((before_slash, _)) = s.split_once('/') {
        s = before_slash.trim();
    }
    if s.is_empty() || s.chars().any(|c| c.is_whitespace() || c.is_control()) {
        return None;
    }

    // 2. 通配子网、末段区间或 .0 网段简写
    if !s.contains(':') {
        let parts: Vec<&str> = s.split('.').collect();
        if parts.len() == 4 {
            if let (Ok(a), Ok(b), Ok(c)) = (
                parts[0].parse::<u8>(),
                parts[1].parse::<u8>(),
                parts[2].parse::<u8>(),
            ) {
                let base_ip = Ipv4Addr::new(a, b, c, 0);
                let last = parts[3];
                if last == "*" {
                    return is_scannable_private_or_cgnat_ipv4(base_ip)
                        .then(|| format!("{}/24", base_ip));
                }
                if let Some((st_s, en_s)) = last.split_once('-') {
                    let start = st_s.parse::<u8>().ok()?;
                    let end = en_s.parse::<u8>().ok()?;
                    if !is_scannable_private_or_cgnat_ipv4(base_ip)
                        || start < 1
                        || end > 254
                        || start > end
                    {
                        return None;
                    }
                    if start == end {
                        return Some(format!("{}.{}.{}.{}", a, b, c, start));
                    }
                    if start == 1 && end == 254 {
                        return Some(format!("{}/24", base_ip));
                    }
                    return Some(format!("{}.{}.{}.{}-{}", a, b, c, start, end));
                }
                if last == "0" && is_scannable_private_or_cgnat_ipv4(base_ip) {
                    return Some(format!("{}/24", base_ip));
                }
            }
        }
    }

    // 3. 单节点（默认端口 9581 归一为无端口形式）
    if let Ok(sa) = s.parse::<SocketAddr>() {
        if sa.port() == DISCOVERY_UDP_PORT {
            return Some(sa.ip().to_string());
        }
        return Some(sa.to_string());
    }
    if let Some((h, p_str)) = s.rsplit_once(':') {
        if !h.contains(':') {
            if let Ok(port) = p_str.parse::<u16>() {
                if port == 0 {
                    return None;
                }
                if port == DISCOVERY_UDP_PORT {
                    return Some(h.to_string());
                }
                return Some(format!("{}:{}", h, port));
            }
        }
    }
    Some(s.to_string())
}

pub fn expand_entry_ipv4s(entry: &str) -> Option<Vec<Ipv4Addr>> {
    if let Some((ip_part, prefix_part)) = entry.split_once('/') {
        let ip = ip_part.parse::<Ipv4Addr>().ok()?;
        let prefix_len = prefix_part.parse::<u8>().ok()?;
        if !(MIN_SUBNET_PREFIX_LEN..=31).contains(&prefix_len)
            || !is_scannable_private_or_cgnat_ipv4(ip)
        {
            return Some(Vec::new());
        }
        let mask = !0u32 << (32 - prefix_len);
        let net = u32::from(ip) & mask;
        let bcast = net | !mask;
        let (first, last) = if prefix_len == 31 {
            (net, bcast)
        } else {
            (net + 1, bcast - 1)
        };
        let mut out = Vec::with_capacity((last - first + 1) as usize);
        for cur in first..=last {
            out.push(Ipv4Addr::from(cur));
        }
        return Some(out);
    }
    if !entry.contains(':') {
        let parts: Vec<&str> = entry.split('.').collect();
        if parts.len() == 4 {
            if let (Ok(a), Ok(b), Ok(c), Some((st_s, en_s))) = (
                parts[0].parse::<u8>(),
                parts[1].parse::<u8>(),
                parts[2].parse::<u8>(),
                parts[3].split_once('-'),
            ) {
                let base_ip = Ipv4Addr::new(a, b, c, 0);
                if let (Ok(start), Ok(end)) = (st_s.parse::<u8>(), en_s.parse::<u8>()) {
                    if is_scannable_private_or_cgnat_ipv4(base_ip)
                        && start >= 1
                        && end <= 254
                        && start <= end
                    {
                        return Some((start..=end).map(|h| Ipv4Addr::new(a, b, c, h)).collect());
                    }
                }
                return Some(Vec::new());
            }
        }
    }
    None
}

pub fn entry_matches_host(entry: &str, host: &str) -> bool {
    let clean = host.trim();
    if clean.is_empty() {
        return false;
    }
    if let Some((ip_part, prefix_part)) = entry.split_once('/') {
        if let (Ok(net_ip), Ok(host_ip), Ok(prefix_len)) = (
            ip_part.parse::<Ipv4Addr>(),
            clean.parse::<Ipv4Addr>(),
            prefix_part.parse::<u8>(),
        ) {
            if (MIN_SUBNET_PREFIX_LEN..=32).contains(&prefix_len) {
                let mask = if prefix_len == 0 {
                    0
                } else {
                    !0u32 << (32 - prefix_len)
                };
                return (u32::from(net_ip) & mask) == (u32::from(host_ip) & mask);
            }
        }
        return false;
    }
    if !entry.contains(':') {
        let parts: Vec<&str> = entry.split('.').collect();
        if parts.len() == 4 {
            if let (Ok(a), Ok(b), Ok(c), Some((st_s, en_s)), Ok(target_ip)) = (
                parts[0].parse::<u8>(),
                parts[1].parse::<u8>(),
                parts[2].parse::<u8>(),
                parts[3].split_once('-'),
                clean.parse::<Ipv4Addr>(),
            ) {
                if let (Ok(start), Ok(end)) = (st_s.parse::<u8>(), en_s.parse::<u8>()) {
                    let t = target_ip.octets();
                    return t[0] == a && t[1] == b && t[2] == c && t[3] >= start && t[3] <= end;
                }
            }
        }
    }
    let entry_host = entry
        .rsplit_once(':')
        .filter(|(h, _)| !h.contains(':'))
        .map(|(h, _)| h)
        .unwrap_or(entry);
    entry_host.eq_ignore_ascii_case(clean)
}

/// 解析保存的对端条目为一组待探测 UDP 目标地址（支持单 IP、主机名、CIDR 子网及 IP 范围）。
/// 若未写端口则默认发往 `9581`；若用户填了自定义端口（如误填 TCP `9580`），同时探测该端口与 `9581`。
fn resolve_entry_targets(entry: &str) -> Vec<SocketAddr> {
    let trimmed = entry.trim();
    if trimmed.is_empty() {
        return Vec::new();
    }
    if let Some(ipv4s) = expand_entry_ipv4s(trimmed) {
        let own = local_usable_ipv4s();
        return ipv4s
            .into_iter()
            .filter(|ip| !own.contains(ip))
            .map(|ip| SocketAddr::new(IpAddr::V4(ip), DISCOVERY_UDP_PORT))
            .collect();
    }
    let mut candidates: Vec<(String, u16)> = Vec::new();
    if let Ok(sa) = trimmed.parse::<SocketAddr>() {
        let host = sa.ip().to_string();
        candidates.push((host.clone(), sa.port()));
        if sa.port() != DISCOVERY_UDP_PORT {
            candidates.push((host, DISCOVERY_UDP_PORT));
        }
    } else if let Ok(ip) = trimmed.parse::<IpAddr>() {
        candidates.push((ip.to_string(), DISCOVERY_UDP_PORT));
    } else if let Some((h, p_str)) = trimmed.rsplit_once(':') {
        if !h.contains(':') {
            if let Ok(port) = p_str.parse::<u16>() {
                candidates.push((h.to_string(), port));
                if port != DISCOVERY_UDP_PORT {
                    candidates.push((h.to_string(), DISCOVERY_UDP_PORT));
                }
            } else {
                candidates.push((trimmed.to_string(), DISCOVERY_UDP_PORT));
            }
        } else {
            candidates.push((trimmed.to_string(), DISCOVERY_UDP_PORT));
        }
    } else {
        candidates.push((trimmed.to_string(), DISCOVERY_UDP_PORT));
    }

    let mut addrs = Vec::new();
    for (host, port) in candidates {
        if let Ok(resolved) = (host.as_str(), port).to_socket_addrs() {
            for sa in resolved {
                if !addrs.contains(&sa) {
                    addrs.push(sa);
                }
            }
        }
    }
    addrs
}

/// 持久化 `vpn_peers.json`（与 `trust.json` / `settings.json` 同目录）。
#[derive(Debug, Clone)]
pub struct VpnPeerStore {
    path: PathBuf,
}

impl VpnPeerStore {
    pub fn new() -> Self {
        let base = paths::state_dir().unwrap_or_else(|| std::env::temp_dir().join("MeshDrop"));
        Self {
            path: base.join("vpn_peers.json"),
        }
    }

    pub fn at(path: PathBuf) -> Self {
        Self { path }
    }

    pub fn load(&self) -> Vec<String> {
        let Ok(bytes) = std::fs::read(&self.path) else {
            return Vec::new();
        };
        let raw: Vec<String> = serde_json::from_slice(&bytes).unwrap_or_default();
        let mut out = Vec::new();
        for item in raw {
            if let Some(norm) = normalize_peer_entry(&item) {
                if !out.contains(&norm) {
                    out.push(norm);
                }
            }
        }
        out
    }

    pub fn save(&self, peers: &[String]) {
        if let Some(dir) = self.path.parent() {
            let _ = std::fs::create_dir_all(dir);
        }
        if let Ok(data) = serde_json::to_vec_pretty(peers) {
            let tmp = self.path.with_extension("json.tmp");
            if std::fs::write(&tmp, data).is_ok() {
                let _ = std::fs::rename(tmp, &self.path);
            }
        }
    }
}

impl Default for VpnPeerStore {
    fn default() -> Self {
        Self::new()
    }
}

/// 若本机安装了 Tailscale CLI，提取在线对端的 Tailscale IPv4 列表用于单播探测。
fn harvest_tailscale_ipv4s_blocking() -> Vec<Ipv4Addr> {
    let output = match std::process::Command::new("tailscale")
        .args(["status", "--json"])
        .output()
    {
        Ok(o) if o.status.success() => o.stdout,
        _ => return Vec::new(),
    };
    let Ok(val) = serde_json::from_slice::<serde_json::Value>(&output) else {
        return Vec::new();
    };
    let mut self_ips = HashSet::new();
    if let Some(arr) = val
        .get("Self")
        .and_then(|s| s.get("TailscaleIPs"))
        .and_then(|x| x.as_array())
    {
        for ip_v in arr {
            if let Some(ip) = ip_v.as_str().and_then(|s| s.parse::<Ipv4Addr>().ok()) {
                self_ips.insert(ip);
            }
        }
    }

    let mut peers = Vec::new();
    if let Some(peer_map) = val.get("Peer").and_then(|p| p.as_object()) {
        for (_k, peer_obj) in peer_map {
            let online = peer_obj
                .get("Online")
                .and_then(|b| b.as_bool())
                .unwrap_or(true);
            if !online {
                continue;
            }
            if let Some(arr) = peer_obj.get("TailscaleIPs").and_then(|x| x.as_array()) {
                for ip_v in arr {
                    if let Some(ip) = ip_v.as_str().and_then(|s| s.parse::<Ipv4Addr>().ok()) {
                        if !self_ips.contains(&ip) && is_usable_vpn_ipv4(ip) && !peers.contains(&ip)
                        {
                            peers.push(ip);
                        }
                    }
                }
            }
        }
    }
    peers
}

enum VpnCmd {
    Refresh,
    EvictEntry(String),
}

#[derive(Clone)]
pub struct VpnDiscoveryHandle {
    store: VpnPeerStore,
    saved_peers: Arc<Mutex<Vec<String>>>,
    saved_peers_tx: watch::Sender<Vec<String>>,
    pub saved_peers_rx: watch::Receiver<Vec<String>>,
    pub devices_rx: watch::Receiver<Vec<Device>>,
    cmd_tx: mpsc::UnboundedSender<VpnCmd>,
}

impl VpnDiscoveryHandle {
    pub fn add_peer(&self, raw: &str) -> bool {
        let Some(norm) = normalize_peer_entry(raw) else {
            return false;
        };
        let mut guard = self.saved_peers.lock().unwrap();
        let inserted = if !guard.contains(&norm) {
            guard.push(norm);
            self.store.save(&guard);
            let _ = self.saved_peers_tx.send(guard.clone());
            true
        } else {
            false
        };
        drop(guard);
        let _ = self.cmd_tx.send(VpnCmd::Refresh);
        inserted
    }

    pub fn remove_peer(&self, raw: &str) -> bool {
        let target = normalize_peer_entry(raw).unwrap_or_else(|| raw.trim().to_string());
        if target.is_empty() {
            return false;
        }
        let mut guard = self.saved_peers.lock().unwrap();
        let before = guard.len();
        guard.retain(|x| x != &target && x != raw.trim());
        let removed = guard.len() != before;
        if removed {
            self.store.save(&guard);
            let _ = self.saved_peers_tx.send(guard.clone());
        }
        drop(guard);
        let _ = self.cmd_tx.send(VpnCmd::EvictEntry(target));
        removed
    }

    pub fn refresh(&self) {
        let _ = self.cmd_tx.send(VpnCmd::Refresh);
    }

    pub fn saved_peers(&self) -> Vec<String> {
        self.saved_peers.lock().unwrap().clone()
    }
}

/// 合并 mDNS 设备与 VPN 单播发现设备：按 `id` 和 `fingerprint` 去重，若同时存在优先保留 LAN。
pub fn merge_lan_and_vpn(lan: &[Device], vpn: &[Device]) -> Vec<Device> {
    let mut merged: Vec<Device> = lan.to_vec();
    let seen_ids: HashSet<&str> = lan.iter().map(|d| d.id.as_str()).collect();
    let seen_fps: HashSet<&str> = lan.iter().map(|d| d.fingerprint.as_str()).collect();

    for d in vpn {
        if seen_ids.contains(d.id.as_str()) || seen_fps.contains(d.fingerprint.as_str()) {
            continue;
        }
        merged.push(d.clone());
    }
    merged.sort_by(|a, b| a.name.cmp(&b.name).then_with(|| a.id.cmp(&b.id)));
    merged
}

pub async fn start(
    identity: Arc<Identity>,
    display_name: String,
    model: Option<String>,
    tcp_port: u16,
    visible_on_lan: Arc<AtomicBool>,
) -> VpnDiscoveryHandle {
    start_with_ports(
        identity,
        display_name,
        model,
        tcp_port,
        DISCOVERY_UDP_PORT,
        visible_on_lan,
        VpnPeerStore::new(),
    )
    .await
}

pub async fn start_with_ports(
    identity: Arc<Identity>,
    display_name: String,
    model: Option<String>,
    tcp_port: u16,
    udp_port: u16,
    visible_on_lan: Arc<AtomicBool>,
    store: VpnPeerStore,
) -> VpnDiscoveryHandle {
    let initial_saved = store.load();
    let (saved_peers_tx, saved_peers_rx) = watch::channel(initial_saved.clone());
    let saved_peers = Arc::new(Mutex::new(initial_saved));
    let (devices_tx, devices_rx) = watch::channel(Vec::<Device>::new());
    let (cmd_tx, mut cmd_rx) = mpsc::unbounded_channel::<VpnCmd>();

    let sock = match UdpSocket::bind(("0.0.0.0", udp_port)).await {
        Ok(s) => {
            if let Ok(local) = s.local_addr() {
                info!("VPN unicast discovery listening on UDP {}", local);
            }
            Some(Arc::new(s))
        }
        Err(e) => {
            warn!(
                "UDP discovery port {} busy ({}), binding ephemeral socket for probing",
                udp_port, e
            );
            UdpSocket::bind("0.0.0.0:0").await.ok().map(Arc::new)
        }
    };

    if let Some(sock) = sock {
        let saved_for_loop = saved_peers.clone();
        tokio::spawn(async move {
            let beacon = DiscoveryBeacon {
                m: REPLY_MAGIC.to_string(),
                v: 1,
                id: identity.id.clone(),
                name: display_name,
                os: DeviceOS::CURRENT.as_str().to_string(),
                model,
                fp: identity.fingerprint.clone(),
                port: tcp_port,
            };
            let reply_bytes = serde_json::to_vec(&beacon).unwrap_or_default();

            let mut discovered: HashMap<String, (Device, Instant)> = HashMap::new();
            let mut learned_peers: HashMap<Ipv4Addr, Instant> = HashMap::new();
            let mut last_reverse_probe: HashMap<SocketAddr, Instant> = HashMap::new();
            let mut recv_buf = vec![0u8; 2048];
            let mut probe_tick = tokio::time::interval(PROBE_INTERVAL);
            probe_tick.set_missed_tick_behavior(tokio::time::MissedTickBehavior::Skip);
            let mut sweep_tick = tokio::time::interval(SWEEP_INTERVAL);
            sweep_tick.set_missed_tick_behavior(tokio::time::MissedTickBehavior::Skip);

            loop {
                tokio::select! {
                    res = sock.recv_from(&mut recv_buf) => {
                        let Ok((n, addr)) = res else { continue };
                        let pkt = &recv_buf[..n];
                        if pkt.starts_with(PROBE_MAGIC) {
                            if visible_on_lan.load(Ordering::Relaxed) && !reply_bytes.is_empty() {
                                let _ = sock.send_to(&reply_bytes, addr).await;
                            }
                            let sender_v4 = match addr.ip() {
                                IpAddr::V4(v4) => Some(v4),
                                IpAddr::V6(v6) => v6.to_ipv4_mapped(),
                            };
                            if let Some(v4) = sender_v4 {
                                let now = Instant::now();
                                if is_usable_vpn_ipv4(v4) {
                                    learned_peers.insert(v4, now);
                                    if learned_peers.len() > MAX_LEARNED_PEERS {
                                        if let Some(oldest) = learned_peers
                                            .iter()
                                            .min_by_key(|(_, ts)| **ts)
                                            .map(|(ip, _)| *ip)
                                        {
                                            learned_peers.remove(&oldest);
                                        }
                                    }
                                }
                                let key = if v4.is_loopback() {
                                    addr
                                } else {
                                    SocketAddr::new(IpAddr::V4(v4), DISCOVERY_UDP_PORT)
                                };
                                let should_probe = last_reverse_probe
                                    .get(&key)
                                    .map(|prev| now.duration_since(*prev) >= REVERSE_PROBE_COOLDOWN)
                                    .unwrap_or(true);
                                if should_probe {
                                    last_reverse_probe.insert(key, now);
                                    if !v4.is_loopback() {
                                        let _ = sock
                                            .send_to(
                                                PROBE_MAGIC,
                                                SocketAddr::new(IpAddr::V4(v4), DISCOVERY_UDP_PORT),
                                            )
                                            .await;
                                    }
                                    if addr.port() != DISCOVERY_UDP_PORT {
                                        let _ = sock.send_to(PROBE_MAGIC, addr).await;
                                    }
                                }
                            }
                        } else if let Some(dev) = parse_beacon_packet(pkt, addr, &identity.id) {
                            let changed = match discovered.get(&dev.id) {
                                Some((old, _)) => old != &dev,
                                None => true,
                            };
                            discovered.insert(dev.id.clone(), (dev, Instant::now()));
                            if changed {
                                publish_discovered(&devices_tx, &discovered);
                            }
                        }
                    }
                    _ = probe_tick.tick() => {
                        let entries = saved_for_loop.lock().unwrap().clone();
                        let learned: Vec<Ipv4Addr> = learned_peers.keys().copied().collect();
                        let sock_probe = sock.clone();
                        tokio::spawn(async move {
                            probe_once(sock_probe, entries, learned).await;
                        });
                    }
                    _ = sweep_tick.tick() => {
                        let now = Instant::now();
                        let before = discovered.len();
                        discovered.retain(|_, (_, ts)| now.duration_since(*ts) <= PEER_TTL);
                        if discovered.len() != before {
                            publish_discovered(&devices_tx, &discovered);
                        }
                        learned_peers.retain(|_, ts| now.duration_since(*ts) <= LEARNED_PEER_TTL);
                        last_reverse_probe.retain(|_, ts| now.duration_since(*ts) <= LEARNED_PEER_TTL);
                    }
                    Some(cmd) = cmd_rx.recv() => {
                        match cmd {
                            VpnCmd::Refresh => {
                                let entries = saved_for_loop.lock().unwrap().clone();
                                let learned: Vec<Ipv4Addr> = learned_peers.keys().copied().collect();
                                let sock_probe = sock.clone();
                                tokio::spawn(async move {
                                    probe_once(sock_probe, entries, learned).await;
                                });
                            }
                            VpnCmd::EvictEntry(removed_entry) => {
                                let remaining = saved_for_loop.lock().unwrap().clone();
                                let before = discovered.len();
                                discovered.retain(|_, (d, _)| {
                                    let Some(host) = d.host.as_deref() else {
                                        return true;
                                    };
                                    let hit_removed = entry_matches_host(&removed_entry, host);
                                    let hit_remaining = remaining.iter().any(|e| entry_matches_host(e, host));
                                    !hit_removed || hit_remaining
                                });
                                if discovered.len() != before {
                                    publish_discovered(&devices_tx, &discovered);
                                }
                            }
                        }
                    }
                }
            }
        });
    }

    VpnDiscoveryHandle {
        store,
        saved_peers,
        saved_peers_tx,
        saved_peers_rx,
        devices_rx,
        cmd_tx,
    }
}

fn publish_discovered(
    tx: &watch::Sender<Vec<Device>>,
    map: &HashMap<String, (Device, Instant)>,
) {
    let mut list: Vec<Device> = map.values().map(|(d, _)| d.clone()).collect();
    list.sort_by(|a, b| a.name.cmp(&b.name).then_with(|| a.id.cmp(&b.id)));
    let _ = tx.send(list);
}

pub fn parse_beacon_packet(pkt: &[u8], sender: SocketAddr, self_id: &str) -> Option<Device> {
    let b: DiscoveryBeacon = serde_json::from_slice(pkt).ok()?;
    if b.m != REPLY_MAGIC || b.v < 1 || b.port == 0 {
        return None;
    }
    if b.id == self_id || !is_valid_hex32(&b.id) || !is_valid_hex32(&b.fp) {
        return None;
    }
    let os = DeviceOS::parse(&b.os).unwrap_or(DeviceOS::Linux);
    let host_ip = match sender.ip() {
        IpAddr::V4(v4) => v4.to_string(),
        IpAddr::V6(v6) => v6
            .to_ipv4_mapped()
            .map(|v4| v4.to_string())
            .unwrap_or_else(|| v6.to_string()),
    };
    Some(Device {
        id: b.id,
        name: b.name,
        os,
        model: b.model,
        fingerprint: b.fp,
        port: b.port,
        protocol_version: b.v,
        host: Some(host_ip),
        via_vpn: true,
    })
}

async fn probe_once(sock: Arc<UdpSocket>, saved_entries: Vec<String>, learned_ips: Vec<Ipv4Addr>) {
    let mut targets: Vec<SocketAddr> = Vec::new();
    let mut seen: HashSet<SocketAddr> = HashSet::new();

    // 1. 已保存的直连/VPN 对端或跨网段子网（支持域名解析，故放到 spawn_blocking）
    if !saved_entries.is_empty() {
        if let Ok(resolved) = tokio::task::spawn_blocking(move || {
            let mut v = Vec::new();
            for entry in saved_entries {
                v.extend(resolve_entry_targets(&entry));
            }
            v
        })
        .await
        {
            for sa in resolved {
                if seen.insert(sa) {
                    targets.push(sa);
                }
            }
        }
    }

    // 1b. 入站探测自动学习到的跨网段对端 IP
    let own_ips = local_usable_ipv4s();
    for ip in learned_ips {
        if !own_ips.contains(&ip) {
            let sa = SocketAddr::new(IpAddr::V4(ip), DISCOVERY_UDP_PORT);
            if seen.insert(sa) {
                targets.push(sa);
            }
        }
    }

    // 2. Tailscale 在线对端 IP（若本机装有 tailscale CLI）
    if let Ok(Ok(ts_ips)) = tokio::time::timeout(
        Duration::from_millis(1500),
        tokio::task::spawn_blocking(harvest_tailscale_ipv4s_blocking),
    )
    .await
    {
        for ip in ts_ips {
            let sa = SocketAddr::new(IpAddr::V4(ip), DISCOVERY_UDP_PORT);
            if seen.insert(sa) {
                targets.push(sa);
            }
        }
    }

    // 3. 活跃私有 VPN 接口的 /24 子网扫描（10.x.y.1..254, 172.16..31.y.1..254, 192.168.y.1..254）
    let vpn_ifaces = detect_vpn_interfaces();
    for sub in vpn_ifaces {
        let should_scan_24 = is_rfc1918_ipv4(sub.addr)
            || (is_cgnat_ipv4(sub.addr) && sub.prefix_len >= 24);
        if !should_scan_24 {
            continue;
        }
        let oct = sub.addr.octets();
        for host in 1u8..=254u8 {
            if host == oct[3] {
                continue;
            }
            let ip = Ipv4Addr::new(oct[0], oct[1], oct[2], host);
            let sa = SocketAddr::new(IpAddr::V4(ip), DISCOVERY_UDP_PORT);
            if seen.insert(sa) {
                targets.push(sa);
            }
        }
    }

    debug!("VPN unicast probing {} target(s)", targets.len());
    for (idx, target) in targets.into_iter().enumerate() {
        let _ = sock.send_to(PROBE_MAGIC, target).await;
        if idx % 64 == 63 {
            tokio::time::sleep(Duration::from_millis(2)).await;
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn fake_ip_excluded_and_cgnat_accepted() {
        assert!(!is_usable_vpn_ipv4(Ipv4Addr::new(198, 18, 0, 1)));
        assert!(!is_usable_vpn_ipv4(Ipv4Addr::new(198, 19, 255, 254)));
        assert!(!is_usable_vpn_ipv4(Ipv4Addr::new(127, 0, 0, 1)));
        assert!(!is_usable_vpn_ipv4(Ipv4Addr::new(169, 254, 1, 2)));
        assert!(is_usable_vpn_ipv4(Ipv4Addr::new(100, 64, 12, 34)));
        assert!(is_cgnat_ipv4(Ipv4Addr::new(100, 100, 1, 2)));
        assert!(!is_cgnat_ipv4(Ipv4Addr::new(100, 128, 0, 1)));
    }

    #[test]
    fn merge_prefers_lan_over_vpn() {
        let id = "00112233445566778899aabbccddeeff".to_string();
        let fp = "ffeeddccbbaa99887766554433221100".to_string();
        let lan_dev = Device {
            id: id.clone(),
            name: "Peer".into(),
            os: DeviceOS::Linux,
            model: None,
            fingerprint: fp.clone(),
            port: 9580,
            protocol_version: 1,
            host: Some("192.168.1.20".into()),
            via_vpn: false,
        };
        let vpn_dup = Device {
            host: Some("100.64.0.20".into()),
            via_vpn: true,
            ..lan_dev.clone()
        };
        let vpn_only = Device {
            id: "11112222333344445555666677778888".into(),
            name: "RemoteVPN".into(),
            os: DeviceOS::Windows,
            model: Some("Windows PC".into()),
            fingerprint: "88887777666655554444333322221111".into(),
            port: 9580,
            protocol_version: 1,
            host: Some("100.64.0.99".into()),
            via_vpn: true,
        };
        let merged = merge_lan_and_vpn(&[lan_dev], &[vpn_dup, vpn_only]);
        assert_eq!(merged.len(), 2);
        let peer = merged.iter().find(|d| d.id == id).unwrap();
        assert!(!peer.via_vpn);
        assert_eq!(peer.host.as_deref(), Some("192.168.1.20"));
        let remote = merged.iter().find(|d| d.name == "RemoteVPN").unwrap();
        assert!(remote.via_vpn);
    }

    #[test]
    fn normalizes_and_expands_cross_subnet_entries() {
        assert_eq!(
            normalize_peer_entry("192.168.50.0/24").as_deref(),
            Some("192.168.50.0/24")
        );
        assert_eq!(
            normalize_peer_entry("192.168.50.20/24").as_deref(),
            Some("192.168.50.0/24")
        );
        assert_eq!(
            normalize_peer_entry("192.168.50.20/32").as_deref(),
            Some("192.168.50.20")
        );
        assert_eq!(
            normalize_peer_entry("192.168.50.0").as_deref(),
            Some("192.168.50.0/24")
        );
        assert_eq!(
            normalize_peer_entry("192.168.50.*").as_deref(),
            Some("192.168.50.0/24")
        );
        assert_eq!(
            normalize_peer_entry("192.168.50.1-254").as_deref(),
            Some("192.168.50.0/24")
        );
        assert_eq!(
            normalize_peer_entry("192.168.100.10-20").as_deref(),
            Some("192.168.100.10-20")
        );
        assert_eq!(
            normalize_peer_entry("http://mac.tail.ts.net:9581/path").as_deref(),
            Some("mac.tail.ts.net")
        );
        assert!(normalize_peer_entry("8.8.8.0/24").is_none());
        assert!(normalize_peer_entry("10.0.0.0/16").is_none());
        assert_eq!(expand_entry_ipv4s("192.168.50.0/24").unwrap().len(), 254);
        assert_eq!(expand_entry_ipv4s("192.168.100.10-20").unwrap().len(), 11);
        assert!(entry_matches_host("192.168.50.0/24", "192.168.50.20"));
        assert!(!entry_matches_host("192.168.50.0/24", "192.168.100.5"));
    }

    #[tokio::test]
    async fn udp_unicast_responder_and_prober_discover_peer() {
        let dir_a = std::env::temp_dir().join(format!("mdsd-test-a-{}", uuid::Uuid::new_v4()));
        let dir_b = std::env::temp_dir().join(format!("mdsd-test-b-{}", uuid::Uuid::new_v4()));
        let id_a = Arc::new(Identity {
            id: "aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa".into(),
            fingerprint: "11111111111111111111111111111111".into(),
            signing_key: ed25519_dalek::SigningKey::from_bytes(&[7u8; 32]),
        });
        let id_b = Arc::new(Identity {
            id: "bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb".into(),
            fingerprint: "22222222222222222222222222222222".into(),
            signing_key: ed25519_dalek::SigningKey::from_bytes(&[9u8; 32]),
        });

        // 先抢空闲端口给 A 与 B
        let probe_sock_a = std::net::UdpSocket::bind("127.0.0.1:0").unwrap();
        let port_a = probe_sock_a.local_addr().unwrap().port();
        drop(probe_sock_a);
        let probe_sock_b = std::net::UdpSocket::bind("127.0.0.1:0").unwrap();
        let port_b = probe_sock_b.local_addr().unwrap().port();
        drop(probe_sock_b);

        let vis_a = Arc::new(AtomicBool::new(true));
        let handle_a = start_with_ports(
            id_a.clone(),
            "AlphaNode".into(),
            Some("Linux".into()),
            9580,
            port_a,
            vis_a,
            VpnPeerStore::at(dir_a.join("vpn_peers.json")),
        )
        .await;

        let vis_b = Arc::new(AtomicBool::new(true));
        let handle_b = start_with_ports(
            id_b.clone(),
            "BetaNode".into(),
            Some("Linux".into()),
            9582,
            port_b,
            vis_b,
            VpnPeerStore::at(dir_b.join("vpn_peers.json")),
        )
        .await;

        assert!(handle_b.add_peer(&format!("127.0.0.1:{}", port_a)));

        let mut rx_b = handle_b.devices_rx.clone();
        let found_on_b = tokio::time::timeout(Duration::from_secs(3), async {
            loop {
                {
                    let cur = rx_b.borrow().clone();
                    if let Some(d) = cur.first() {
                        return d.clone();
                    }
                }
                if rx_b.changed().await.is_err() {
                    panic!("devices_rx closed");
                }
            }
        })
        .await
        .expect("discover AlphaNode over UDP unicast");

        assert_eq!(found_on_b.id, id_a.id);
        assert_eq!(found_on_b.name, "AlphaNode");
        assert_eq!(found_on_b.port, 9580);
        assert!(found_on_b.via_vpn);

        // 对称回探：未手动配置对端的 AlphaNode 也应自动发现 BetaNode
        let mut rx_a = handle_a.devices_rx.clone();
        let found_on_a = tokio::time::timeout(Duration::from_secs(3), async {
            loop {
                {
                    let cur = rx_a.borrow().clone();
                    if let Some(d) = cur.first() {
                        return d.clone();
                    }
                }
                if rx_a.changed().await.is_err() {
                    panic!("devices_rx closed");
                }
            }
        })
        .await
        .expect("reverse-discover BetaNode symmetrically");

        assert_eq!(found_on_a.id, id_b.id);
        assert_eq!(found_on_a.name, "BetaNode");
        assert_eq!(found_on_a.port, 9582);

        let _ = std::fs::remove_dir_all(dir_a);
        let _ = std::fs::remove_dir_all(dir_b);
    }
}
