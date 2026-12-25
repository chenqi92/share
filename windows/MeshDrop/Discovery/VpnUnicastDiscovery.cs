using System;
using System.Collections.Concurrent;
using System.Collections.Generic;
using System.Diagnostics;
using System.IO;
using System.Linq;
using System.Net;
using System.Net.Sockets;
using System.Text;
using System.Text.Json;
using System.Text.Json.Serialization;
using System.Threading;
using System.Threading.Tasks;
using MeshDrop.Models;

namespace MeshDrop.Discovery;

/// <summary>
/// 跨平台 VPN / 直连 IP 单播发现（Tailscale / WireGuard / ZeroTier / OpenVPN）。
/// 监听 UDP 0.0.0.0:9581 响应 "MDSD1?"，并每 20s 对已保存节点、Tailscale 在线节点与私有 VPN /24 子网发起单播探测。
/// </summary>
public sealed class VpnUnicastDiscovery : IDisposable
{
    public const ushort DefaultTcpPort = 9580;
    public const ushort DiscoveryUdpPort = 9581;
    public const int MinSubnetPrefixLength = 22;
    private const string ProbeMagic = "MDSD1?";
    private const string ReplyMagic = "MDSD1!";
    private static readonly byte[] s_probeBytes = Encoding.ASCII.GetBytes(ProbeMagic);
    private static readonly TimeSpan s_probeInterval = TimeSpan.FromSeconds(20);
    private static readonly TimeSpan s_peerTtl = TimeSpan.FromSeconds(65);
    private static readonly TimeSpan s_learnedPeerTtl = TimeSpan.FromSeconds(300);
    private static readonly TimeSpan s_reverseProbeCooldown = TimeSpan.FromSeconds(10);
    private const int MaxLearnedPeers = 64;

    private readonly Identity _identity;
    private string _displayName;
    private readonly string? _model;
    private readonly ushort _listenUdpPort;
    private readonly string _peersFilePath;
    private readonly object _storeGate = new();
    private readonly List<string> _savedPeers = new();
    private readonly ConcurrentDictionary<string, (Device Device, DateTimeOffset SeenAt)> _discovered = new(StringComparer.Ordinal);
    private readonly ConcurrentDictionary<IPAddress, DateTimeOffset> _learnedPeers = new();
    private readonly ConcurrentDictionary<string, DateTimeOffset> _lastReverseProbe = new(StringComparer.Ordinal);

    private UdpClient? _udp;
    private CancellationTokenSource? _cts;
    private ushort _tcpPort;
    private volatile bool _advertise = true;
    private IReadOnlyList<Device> _lastPublished = Array.Empty<Device>();

    public event Action<IReadOnlyList<Device>>? DevicesChanged;

    public VpnUnicastDiscovery(
        Identity identity,
        string displayName,
        string? model,
        string? peersFilePath = null,
        ushort listenUdpPort = DiscoveryUdpPort)
    {
        _identity = identity;
        _displayName = displayName;
        _model = model;
        _listenUdpPort = listenUdpPort;
        _peersFilePath = peersFilePath ?? Path.Combine(
            Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData),
            "MeshDrop",
            "vpn_peers.json");
        LoadSavedPeers();
    }

    public IReadOnlyList<string> SavedPeers
    {
        get { lock (_storeGate) return _savedPeers.ToArray(); }
    }

    public static bool IsScannablePrivateOrCgnatIPv4(IPAddress address) =>
        NetworkInterfaceSelector.IsUsableIPv4(address)
        && (NetworkInterfaceSelector.IsRfc1918IPv4(address) || NetworkInterfaceSelector.IsCgnatIPv4(address));

    private static uint IPv4ToUInt32(IPAddress ip)
    {
        var b = ip.GetAddressBytes();
        return ((uint)b[0] << 24) | ((uint)b[1] << 16) | ((uint)b[2] << 8) | b[3];
    }

    private static IPAddress UInt32ToIPv4(uint value) =>
        new(new[] { (byte)(value >> 24), (byte)(value >> 16), (byte)(value >> 8), (byte)value });

    public static string? NormalizePeerEntry(string? raw)
    {
        var s = (raw ?? string.Empty).Trim();
        if (s.Length == 0) return null;
        var hadScheme = false;
        foreach (var scheme in new[] { "meshdrop://", "https://", "http://", "tcp://", "udp://" })
        {
            if (s.StartsWith(scheme, StringComparison.OrdinalIgnoreCase))
            {
                s = s[scheme.Length..].Trim();
                hadScheme = true;
                break;
            }
        }
        if (s.Length == 0 || s.Any(c => char.IsWhiteSpace(c) || char.IsControl(c)))
            return null;

        // 1. CIDR private/CGNAT subnet (e.g. 192.168.50.0/24, /22..32)
        var slash = s.IndexOf('/');
        if (!hadScheme && slash > 0)
        {
            var ipPart = s[..slash].Trim();
            var prefixPart = s[(slash + 1)..].Trim();
            if (!prefixPart.Contains('/') && IPAddress.TryParse(ipPart, out var cidrIp) && cidrIp.AddressFamily == AddressFamily.InterNetwork)
            {
                if (!int.TryParse(prefixPart, out var prefixLen)
                    || prefixLen < MinSubnetPrefixLength
                    || prefixLen > 32
                    || !IsScannablePrivateOrCgnatIPv4(cidrIp))
                {
                    return null;
                }
                if (prefixLen == 32) return cidrIp.ToString();
                var mask = prefixLen == 0 ? 0u : (~0u << (32 - prefixLen));
                var netIp = UInt32ToIPv4(IPv4ToUInt32(cidrIp) & mask);
                return IsScannablePrivateOrCgnatIPv4(netIp) ? $"{netIp}/{prefixLen}" : null;
            }
        }

        if (slash >= 0) s = s[..slash].Trim();
        if (s.Length == 0 || s.Any(c => char.IsWhiteSpace(c) || char.IsControl(c)))
            return null;

        // 2. Wildcard / last-octet range / bare .0 private subnet shorthand
        if (!s.Contains(':'))
        {
            var parts = s.Split('.');
            if (parts.Length == 4
                && byte.TryParse(parts[0], out var a)
                && byte.TryParse(parts[1], out var b)
                && byte.TryParse(parts[2], out var c))
            {
                var baseIp = new IPAddress(new byte[] { a, b, c, 0 });
                var last = parts[3];
                if (last == "*")
                    return IsScannablePrivateOrCgnatIPv4(baseIp) ? $"{baseIp}/24" : null;
                var dash = last.IndexOf('-');
                if (dash > 0)
                {
                    if (!IsScannablePrivateOrCgnatIPv4(baseIp)
                        || !byte.TryParse(last[..dash], out var start)
                        || !byte.TryParse(last[(dash + 1)..], out var end)
                        || start < 1 || end > 254 || start > end)
                    {
                        return null;
                    }
                    if (start == end) return $"{a}.{b}.{c}.{start}";
                    if (start == 1 && end == 254) return $"{baseIp}/24";
                    return $"{a}.{b}.{c}.{start}-{end}";
                }
                if (last == "0" && IsScannablePrivateOrCgnatIPv4(baseIp))
                    return $"{baseIp}/24";
            }
        }

        // 3. Single host or host:port (strip default port 9581)
        var colon = s.LastIndexOf(':');
        if (colon > 0 && !s[..colon].Contains(':'))
        {
            if (!ushort.TryParse(s[(colon + 1)..], out var p) || p == 0)
                return null;
            return p == DiscoveryUdpPort ? s[..colon] : $"{s[..colon]}:{p}";
        }
        return s;
    }

    public static IReadOnlyList<IPAddress>? ExpandPeerEntryIPv4Addresses(string entry)
    {
        var trimmed = (entry ?? string.Empty).Trim();
        var slash = trimmed.IndexOf('/');
        if (slash > 0)
        {
            if (!IPAddress.TryParse(trimmed[..slash], out var ip)
                || ip.AddressFamily != AddressFamily.InterNetwork
                || !int.TryParse(trimmed[(slash + 1)..], out var prefixLen)
                || prefixLen < MinSubnetPrefixLength
                || prefixLen > 31
                || !IsScannablePrivateOrCgnatIPv4(ip))
            {
                return Array.Empty<IPAddress>();
            }
            var mask = ~0u << (32 - prefixLen);
            var net = IPv4ToUInt32(ip) & mask;
            var bcast = net | ~mask;
            var first = prefixLen == 31 ? net : net + 1;
            var last = prefixLen == 31 ? bcast : bcast - 1;
            var list = new List<IPAddress>((int)(last - first + 1));
            for (var cur = first; ; cur++)
            {
                list.Add(UInt32ToIPv4(cur));
                if (cur == last) break;
            }
            return list;
        }
        if (!trimmed.Contains(':'))
        {
            var parts = trimmed.Split('.');
            if (parts.Length == 4)
            {
                var dash = parts[3].IndexOf('-');
                if (dash > 0)
                {
                    if (!byte.TryParse(parts[0], out var a)
                        || !byte.TryParse(parts[1], out var b)
                        || !byte.TryParse(parts[2], out var c)
                        || !byte.TryParse(parts[3][..dash], out var start)
                        || !byte.TryParse(parts[3][(dash + 1)..], out var end))
                    {
                        return Array.Empty<IPAddress>();
                    }
                    var baseIp = new IPAddress(new byte[] { a, b, c, 0 });
                    if (!IsScannablePrivateOrCgnatIPv4(baseIp) || start < 1 || end > 254 || start > end)
                        return Array.Empty<IPAddress>();
                    var list = new List<IPAddress>(end - start + 1);
                    for (int h = start; h <= end; h++)
                        list.Add(new IPAddress(new byte[] { a, b, c, (byte)h }));
                    return list;
                }
            }
        }
        return null;
    }

    public static bool EntryMatchesHost(string entry, string? host)
    {
        var clean = (host ?? string.Empty).Trim();
        if (clean.Length == 0) return false;
        var trimmed = (entry ?? string.Empty).Trim();
        var slash = trimmed.IndexOf('/');
        if (slash > 0)
        {
            if (!IPAddress.TryParse(trimmed[..slash], out var netIp)
                || netIp.AddressFamily != AddressFamily.InterNetwork
                || !IPAddress.TryParse(clean, out var hostIp)
                || hostIp.AddressFamily != AddressFamily.InterNetwork
                || !int.TryParse(trimmed[(slash + 1)..], out var prefixLen)
                || prefixLen < MinSubnetPrefixLength || prefixLen > 32)
            {
                return false;
            }
            var mask = prefixLen == 0 ? 0u : (~0u << (32 - prefixLen));
            return (IPv4ToUInt32(netIp) & mask) == (IPv4ToUInt32(hostIp) & mask);
        }
        if (!trimmed.Contains(':'))
        {
            var parts = trimmed.Split('.');
            if (parts.Length == 4)
            {
                var dash = parts[3].IndexOf('-');
                if (dash > 0
                    && byte.TryParse(parts[0], out var a)
                    && byte.TryParse(parts[1], out var b)
                    && byte.TryParse(parts[2], out var c)
                    && byte.TryParse(parts[3][..dash], out var start)
                    && byte.TryParse(parts[3][(dash + 1)..], out var end)
                    && IPAddress.TryParse(clean, out var targetIp)
                    && targetIp.AddressFamily == AddressFamily.InterNetwork)
                {
                    var tb = targetIp.GetAddressBytes();
                    return tb[0] == a && tb[1] == b && tb[2] == c && tb[3] >= start && tb[3] <= end;
                }
            }
        }
        var hostOnly = trimmed.Contains(':') && !trimmed.StartsWith('[')
            ? trimmed[..trimmed.LastIndexOf(':')]
            : trimmed;
        return string.Equals(hostOnly, clean, StringComparison.OrdinalIgnoreCase);
    }

    public bool AddPeer(string? raw)
    {
        var norm = NormalizePeerEntry(raw);
        if (norm is null) return false;
        var added = false;
        lock (_storeGate)
        {
            if (!_savedPeers.Contains(norm, StringComparer.OrdinalIgnoreCase))
            {
                _savedPeers.Add(norm);
                SavePeersLocked();
                added = true;
            }
        }
        RefreshNow();
        return added;
    }

    public bool RemovePeer(string? raw)
    {
        var norm = NormalizePeerEntry(raw) ?? (raw ?? string.Empty).Trim();
        if (norm.Length == 0) return false;
        var removed = false;
        string[] remaining;
        lock (_storeGate)
        {
            var before = _savedPeers.Count;
            _savedPeers.RemoveAll(x => string.Equals(x, norm, StringComparison.OrdinalIgnoreCase)
                                       || string.Equals(x, raw?.Trim(), StringComparison.OrdinalIgnoreCase));
            removed = _savedPeers.Count != before;
            if (removed) SavePeersLocked();
            remaining = _savedPeers.ToArray();
        }
        var evicted = false;
        foreach (var kv in _discovered.ToArray())
        {
            var devHost = kv.Value.Device.Host;
            if (EntryMatchesHost(norm, devHost) && !remaining.Any(r => EntryMatchesHost(r, devHost)))
            {
                if (_discovered.TryRemove(kv.Key, out _)) evicted = true;
            }
        }
        if (evicted) PublishIfChanged();
        return removed;
    }

    public void Start(ushort tcpPort, string? displayName = null, bool advertise = true)
    {
        Stop();
        if (!string.IsNullOrEmpty(displayName)) _displayName = displayName;
        _tcpPort = tcpPort;
        _advertise = advertise;

        UdpClient? udp = null;
        try
        {
            udp = new UdpClient(new IPEndPoint(IPAddress.Any, _listenUdpPort));
        }
        catch
        {
            try { udp = new UdpClient(new IPEndPoint(IPAddress.Any, 0)); }
            catch { udp = null; }
        }

        if (udp is null) return;
        _udp = udp;
        var cts = new CancellationTokenSource();
        _cts = cts;

        _ = ReceiveLoopAsync(udp, cts.Token);
        _ = ProbeLoopAsync(udp, cts.Token);
    }

    public void SetAdvertising(bool advertise) => _advertise = advertise;

    public void SetDisplayName(string displayName)
    {
        if (!string.IsNullOrWhiteSpace(displayName))
            _displayName = displayName.Trim();
    }

    public void RefreshNow()
    {
        if (_udp is { } udp && _cts is { IsCancellationRequested: false } cts)
            _ = Task.Run(() => ProbeOnceAsync(udp, cts.Token));
    }

    public void Stop()
    {
        var cts = _cts;
        _cts = null;
        try { cts?.Cancel(); } catch { }
        try { cts?.Dispose(); } catch { }

        var udp = _udp;
        _udp = null;
        try { udp?.Close(); } catch { }
        try { udp?.Dispose(); } catch { }

        _discovered.Clear();
        _learnedPeers.Clear();
        _lastReverseProbe.Clear();
        _lastPublished = Array.Empty<Device>();
    }

    public void Dispose() => Stop();

    private async Task ReceiveLoopAsync(UdpClient udp, CancellationToken ct)
    {
        while (!ct.IsCancellationRequested)
        {
            UdpReceiveResult res;
            try { res = await udp.ReceiveAsync(ct).ConfigureAwait(false); }
            catch (OperationCanceledException) { break; }
            catch (ObjectDisposedException) { break; }
            catch { continue; }

            var buf = res.Buffer;
            if (buf is null || buf.Length == 0) continue;

            if (StartsWithProbeMagic(buf))
            {
                if (_advertise && _tcpPort > 0)
                {
                    var reply = EncodeBeacon();
                    try { await udp.SendAsync(reply, reply.Length, res.RemoteEndPoint).ConfigureAwait(false); }
                    catch { }
                }
                var senderAddr = res.RemoteEndPoint.Address.IsIPv4MappedToIPv6
                    ? res.RemoteEndPoint.Address.MapToIPv4()
                    : res.RemoteEndPoint.Address;
                if (senderAddr.AddressFamily == AddressFamily.InterNetwork)
                {
                    var now = DateTimeOffset.UtcNow;
                    if (NetworkInterfaceSelector.IsUsableIPv4(senderAddr))
                    {
                        _learnedPeers[senderAddr] = now;
                        if (_learnedPeers.Count > MaxLearnedPeers)
                        {
                            var oldest = _learnedPeers.OrderBy(kv => kv.Value).FirstOrDefault().Key;
                            if (oldest is not null) _learnedPeers.TryRemove(oldest, out _);
                        }
                    }
                    var throttleKey = IPAddress.IsLoopback(senderAddr)
                        ? $"{senderAddr}:{res.RemoteEndPoint.Port}"
                        : senderAddr.ToString();
                    if (!_lastReverseProbe.TryGetValue(throttleKey, out var prev) || now - prev >= s_reverseProbeCooldown)
                    {
                        _lastReverseProbe[throttleKey] = now;
                        if (!IPAddress.IsLoopback(senderAddr))
                        {
                            try { await udp.SendAsync(s_probeBytes, s_probeBytes.Length, new IPEndPoint(senderAddr, DiscoveryUdpPort)).ConfigureAwait(false); }
                            catch { }
                        }
                        if (res.RemoteEndPoint.Port > 0 && res.RemoteEndPoint.Port != DiscoveryUdpPort)
                        {
                            try { await udp.SendAsync(s_probeBytes, s_probeBytes.Length, new IPEndPoint(senderAddr, res.RemoteEndPoint.Port)).ConfigureAwait(false); }
                            catch { }
                        }
                    }
                }
            }
            else if (TryParseBeacon(buf, res.RemoteEndPoint, out var dev) && dev is not null)
            {
                var changed = !_discovered.TryGetValue(dev.Id, out var prev) || prev.Device != dev;
                _discovered[dev.Id] = (dev, DateTimeOffset.UtcNow);
                if (changed) PublishIfChanged();
            }
        }
    }

    private async Task ProbeLoopAsync(UdpClient udp, CancellationToken ct)
    {
        try
        {
            await ProbeOnceAsync(udp, ct).ConfigureAwait(false);
            using var timer = new PeriodicTimer(s_probeInterval);
            while (await timer.WaitForNextTickAsync(ct).ConfigureAwait(false))
            {
                SweepExpired();
                await ProbeOnceAsync(udp, ct).ConfigureAwait(false);
            }
        }
        catch (OperationCanceledException) { }
    }

    private void SweepExpired()
    {
        var now = DateTimeOffset.UtcNow;
        var removed = false;
        foreach (var kv in _discovered.ToArray())
        {
            if (now - kv.Value.SeenAt > s_peerTtl)
            {
                if (_discovered.TryRemove(kv.Key, out _)) removed = true;
            }
        }
        if (removed) PublishIfChanged();
        foreach (var kv in _learnedPeers.ToArray())
        {
            if (now - kv.Value > s_learnedPeerTtl)
                _learnedPeers.TryRemove(kv.Key, out _);
        }
        foreach (var kv in _lastReverseProbe.ToArray())
        {
            if (now - kv.Value > s_learnedPeerTtl)
                _lastReverseProbe.TryRemove(kv.Key, out _);
        }
    }

    private void PublishIfChanged()
    {
        var list = _discovered.Values
            .Select(v => v.Device)
            .OrderBy(d => d.Name, StringComparer.Ordinal)
            .ThenBy(d => d.Id, StringComparer.Ordinal)
            .ToArray();
        if (_lastPublished.SequenceEqual(list)) return;
        _lastPublished = list;
        DevicesChanged?.Invoke(list);
    }

    private async Task ProbeOnceAsync(UdpClient udp, CancellationToken ct)
    {
        var targets = new List<IPEndPoint>();
        var seen = new HashSet<IPEndPoint>();
        var selfIps = new HashSet<IPAddress>(NetworkInterfaceSelector.GetPreferredIPv4Addresses());
        foreach (var vIp in NetworkInterfaceSelector.GetVpnIPv4Addresses())
            selfIps.Add(vIp);

        // 1. Saved VPN / Direct peer endpoints and cross-subnet CIDRs/ranges
        foreach (var entry in SavedPeers)
        {
            var expanded = ExpandPeerEntryIPv4Addresses(entry);
            if (expanded is not null)
            {
                foreach (var ip in expanded)
                {
                    if (selfIps.Contains(ip)) continue;
                    var ep = new IPEndPoint(ip, DiscoveryUdpPort);
                    if (seen.Add(ep)) targets.Add(ep);
                }
            }
            else
            {
                foreach (var ep in await ResolveTargetsAsync(entry, ct).ConfigureAwait(false))
                {
                    if (ep.Port == DiscoveryUdpPort && selfIps.Contains(ep.Address)) continue;
                    if (seen.Add(ep)) targets.Add(ep);
                }
            }
        }

        // 1b. Inbound-learned cross-subnet peer IPs
        foreach (var ip in _learnedPeers.Keys)
        {
            if (selfIps.Contains(ip)) continue;
            var ep = new IPEndPoint(ip, DiscoveryUdpPort);
            if (seen.Add(ep)) targets.Add(ep);
        }

        // 2. Tailscale CLI online peer IPs (if available)
        foreach (var ip in await HarvestTailscalePeersAsync(ct).ConfigureAwait(false))
        {
            var ep = new IPEndPoint(ip, DiscoveryUdpPort);
            if (seen.Add(ep)) targets.Add(ep);
        }

        // 3. Active private VPN /24 subnets (10.x.y.1..254, 172.16..31.y.1..254, 192.168.y.1..254)
        foreach (var (addr, prefixLen) in NetworkInterfaceSelector.GetVpnIPv4Subnets())
        {
            var scan24 = NetworkInterfaceSelector.IsRfc1918IPv4(addr)
                         || (NetworkInterfaceSelector.IsCgnatIPv4(addr) && prefixLen >= 24);
            if (!scan24) continue;
            var b = addr.GetAddressBytes();
            for (var host = 1; host <= 254; host++)
            {
                if (host == b[3]) continue;
                var ep = new IPEndPoint(new IPAddress(new byte[] { b[0], b[1], b[2], (byte)host }), DiscoveryUdpPort);
                if (seen.Add(ep)) targets.Add(ep);
            }
        }

        for (var i = 0; i < targets.Count && !ct.IsCancellationRequested; i++)
        {
            try { await udp.SendAsync(s_probeBytes, s_probeBytes.Length, targets[i]).ConfigureAwait(false); }
            catch { }
            if (i % 64 == 63)
                await Task.Delay(2, ct).ConfigureAwait(false);
        }
    }

    private static async Task<IReadOnlyList<IPEndPoint>> ResolveTargetsAsync(string entry, CancellationToken ct)
    {
        var result = new List<IPEndPoint>();
        var trimmed = entry.Trim();
        if (trimmed.Length == 0) return result;

        var hostPortPairs = new List<(string Host, int Port)>();
        if (IPEndPoint.TryParse(trimmed, out var parsedEp) && parsedEp.Port > 0)
        {
            var h = parsedEp.Address.ToString();
            hostPortPairs.Add((h, parsedEp.Port));
            if (parsedEp.Port != DiscoveryUdpPort)
                hostPortPairs.Add((h, DiscoveryUdpPort));
        }
        else if (IPAddress.TryParse(trimmed, out var parsedIp))
        {
            hostPortPairs.Add((parsedIp.ToString(), DiscoveryUdpPort));
        }
        else
        {
            var colon = trimmed.LastIndexOf(':');
            if (colon > 0 && !trimmed[..colon].Contains(':') && ushort.TryParse(trimmed[(colon + 1)..], out var p) && p > 0)
            {
                var h = trimmed[..colon];
                hostPortPairs.Add((h, p));
                if (p != DiscoveryUdpPort) hostPortPairs.Add((h, DiscoveryUdpPort));
            }
            else
            {
                hostPortPairs.Add((trimmed, DiscoveryUdpPort));
            }
        }

        foreach (var (host, port) in hostPortPairs)
        {
            try
            {
                if (IPAddress.TryParse(host, out var ip))
                {
                    result.Add(new IPEndPoint(ip, port));
                }
                else
                {
                    var addrs = await Dns.GetHostAddressesAsync(host, AddressFamily.InterNetwork, ct).ConfigureAwait(false);
                    foreach (var a in addrs)
                        result.Add(new IPEndPoint(a, port));
                }
            }
            catch { }
        }
        return result;
    }

    private static async Task<IReadOnlyList<IPAddress>> HarvestTailscalePeersAsync(CancellationToken ct)
    {
        var list = new List<IPAddress>();
        try
        {
            var exe = "tailscale";
            var progFiles = Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.ProgramFiles), "Tailscale", "tailscale.exe");
            if (File.Exists(progFiles)) exe = progFiles;

            using var proc = new Process
            {
                StartInfo = new ProcessStartInfo
                {
                    FileName = exe,
                    Arguments = "status --json",
                    CreateNoWindow = true,
                    UseShellExecute = false,
                    RedirectStandardOutput = true,
                    RedirectStandardError = true,
                    StandardOutputEncoding = Encoding.UTF8,
                }
            };
            if (!proc.Start()) return list;

            using var timeoutCts = CancellationTokenSource.CreateLinkedTokenSource(ct);
            timeoutCts.CancelAfter(1500);
            var stdout = await proc.StandardOutput.ReadToEndAsync(timeoutCts.Token).ConfigureAwait(false);
            await proc.WaitForExitAsync(timeoutCts.Token).ConfigureAwait(false);
            if (proc.ExitCode != 0 || string.IsNullOrWhiteSpace(stdout)) return list;

            using var doc = JsonDocument.Parse(stdout);
            var selfIps = new HashSet<IPAddress>();
            if (doc.RootElement.TryGetProperty("Self", out var selfEl)
                && selfEl.TryGetProperty("TailscaleIPs", out var selfArr)
                && selfArr.ValueKind == JsonValueKind.Array)
            {
                foreach (var item in selfArr.EnumerateArray())
                {
                    if (IPAddress.TryParse(item.GetString(), out var ip) && ip.AddressFamily == AddressFamily.InterNetwork)
                        selfIps.Add(ip);
                }
            }

            if (doc.RootElement.TryGetProperty("Peer", out var peersObj) && peersObj.ValueKind == JsonValueKind.Object)
            {
                foreach (var prop in peersObj.EnumerateObject())
                {
                    var p = prop.Value;
                    if (p.TryGetProperty("Online", out var onlineEl) && onlineEl.ValueKind == JsonValueKind.False)
                        continue;
                    if (p.TryGetProperty("TailscaleIPs", out var ipArr) && ipArr.ValueKind == JsonValueKind.Array)
                    {
                        foreach (var item in ipArr.EnumerateArray())
                        {
                            if (IPAddress.TryParse(item.GetString(), out var ip)
                                && ip.AddressFamily == AddressFamily.InterNetwork
                                && !selfIps.Contains(ip)
                                && NetworkInterfaceSelector.IsUsableIPv4(ip))
                            {
                                list.Add(ip);
                            }
                        }
                    }
                }
            }
        }
        catch { }
        return list;
    }

    private byte[] EncodeBeacon()
    {
        var dto = new BeaconWire(
            M: ReplyMagic,
            V: 1,
            Id: _identity.Id,
            Name: _displayName,
            Os: "windows",
            Model: _model,
            Fp: _identity.Fingerprint,
            Port: _tcpPort);
        return JsonSerializer.SerializeToUtf8Bytes(dto);
    }

    private bool TryParseBeacon(byte[] pkt, IPEndPoint remote, out Device? device)
    {
        device = null;
        BeaconWire? dto;
        try { dto = JsonSerializer.Deserialize<BeaconWire>(pkt); }
        catch { return false; }
        if (dto is null || dto.M != ReplyMagic || dto.V < 1 || dto.Port == 0) return false;
        if (dto.Id == _identity.Id || !IsLowerHex32(dto.Id) || !IsLowerHex32(dto.Fp)) return false;

        var os = DeviceOSExtensions.Parse(dto.Os ?? "") ?? DeviceOS.Linux;
        var addr = remote.Address.IsIPv4MappedToIPv6 ? remote.Address.MapToIPv4() : remote.Address;
        device = new Device(
            Id: dto.Id,
            Name: string.IsNullOrWhiteSpace(dto.Name) ? dto.Id[..8] : dto.Name,
            Os: os,
            Model: dto.Model,
            Fingerprint: dto.Fp,
            Port: dto.Port,
            ProtocolVersion: dto.V,
            Host: addr.ToString(),
            ViaVpn: true);
        return true;
    }

    private static bool StartsWithProbeMagic(byte[] buf)
    {
        if (buf.Length < s_probeBytes.Length) return false;
        for (var i = 0; i < s_probeBytes.Length; i++)
            if (buf[i] != s_probeBytes[i]) return false;
        return true;
    }

    private static bool IsLowerHex32(string? s) =>
        s is { Length: 32 } && s.All(c => (c >= '0' && c <= '9') || (c >= 'a' && c <= 'f'));

    private void LoadSavedPeers()
    {
        lock (_storeGate)
        {
            _savedPeers.Clear();
            try
            {
                if (!File.Exists(_peersFilePath)) return;
                var raw = JsonSerializer.Deserialize<List<string>>(File.ReadAllBytes(_peersFilePath));
                if (raw is null) return;
                foreach (var item in raw)
                {
                    var norm = NormalizePeerEntry(item);
                    if (norm is not null && !_savedPeers.Contains(norm, StringComparer.OrdinalIgnoreCase))
                        _savedPeers.Add(norm);
                }
            }
            catch { }
        }
    }

    private void SavePeersLocked()
    {
        try
        {
            Directory.CreateDirectory(Path.GetDirectoryName(_peersFilePath)!);
            var bytes = JsonSerializer.SerializeToUtf8Bytes(_savedPeers, new JsonSerializerOptions { WriteIndented = true });
            var tmp = _peersFilePath + ".tmp";
            File.WriteAllBytes(tmp, bytes);
            File.Move(tmp, _peersFilePath, overwrite: true);
        }
        catch { }
    }

    private sealed record BeaconWire(
        [property: JsonPropertyName("m")] string M,
        [property: JsonPropertyName("v")] byte V,
        [property: JsonPropertyName("id")] string Id,
        [property: JsonPropertyName("name")] string Name,
        [property: JsonPropertyName("os")] string? Os,
        [property: JsonPropertyName("model")] [property: JsonIgnore(Condition = JsonIgnoreCondition.WhenWritingNull)] string? Model,
        [property: JsonPropertyName("fp")] string Fp,
        [property: JsonPropertyName("port")] ushort Port);
}
