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
    private const string ProbeMagic = "MDSD1?";
    private const string ReplyMagic = "MDSD1!";
    private static readonly byte[] s_probeBytes = Encoding.ASCII.GetBytes(ProbeMagic);
    private static readonly TimeSpan s_probeInterval = TimeSpan.FromSeconds(20);
    private static readonly TimeSpan s_peerTtl = TimeSpan.FromSeconds(65);

    private readonly Identity _identity;
    private string _displayName;
    private readonly string? _model;
    private readonly string _peersFilePath;
    private readonly object _storeGate = new();
    private readonly List<string> _savedPeers = new();
    private readonly ConcurrentDictionary<string, (Device Device, DateTimeOffset SeenAt)> _discovered = new(StringComparer.Ordinal);

    private UdpClient? _udp;
    private CancellationTokenSource? _cts;
    private ushort _tcpPort;
    private volatile bool _advertise = true;
    private IReadOnlyList<Device> _lastPublished = Array.Empty<Device>();

    public event Action<IReadOnlyList<Device>>? DevicesChanged;

    public VpnUnicastDiscovery(Identity identity, string displayName, string? model, string? peersFilePath = null)
    {
        _identity = identity;
        _displayName = displayName;
        _model = model;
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

    public static string? NormalizePeerEntry(string? raw)
    {
        var s = (raw ?? string.Empty).Trim();
        if (s.Length == 0) return null;
        if (s.StartsWith("https://", StringComparison.OrdinalIgnoreCase)) s = s[8..];
        else if (s.StartsWith("http://", StringComparison.OrdinalIgnoreCase)) s = s[7..];
        var slash = s.IndexOf('/');
        if (slash >= 0) s = s[..slash].Trim();
        if (s.Length == 0 || s.Any(c => char.IsWhiteSpace(c) || char.IsControl(c)))
            return null;
        return s;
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
        lock (_storeGate)
        {
            var before = _savedPeers.Count;
            _savedPeers.RemoveAll(x => string.Equals(x, norm, StringComparison.OrdinalIgnoreCase)
                                       || string.Equals(x, raw?.Trim(), StringComparison.OrdinalIgnoreCase));
            removed = _savedPeers.Count != before;
            if (removed) SavePeersLocked();
        }
        var hostOnly = norm.Contains(':') && !norm.StartsWith('[')
            ? norm[..norm.LastIndexOf(':')]
            : norm;
        var evicted = false;
        foreach (var kv in _discovered.ToArray())
        {
            if (string.Equals(kv.Value.Device.Host, hostOnly, StringComparison.OrdinalIgnoreCase))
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
            udp = new UdpClient(new IPEndPoint(IPAddress.Any, DiscoveryUdpPort));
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

        // 1. Saved VPN / Direct peer endpoints
        foreach (var entry in SavedPeers)
        {
            foreach (var ep in await ResolveTargetsAsync(entry, ct).ConfigureAwait(false))
            {
                if (seen.Add(ep)) targets.Add(ep);
            }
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
