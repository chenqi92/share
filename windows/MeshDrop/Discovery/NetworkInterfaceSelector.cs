using System;
using System.Collections.Generic;
using System.Linq;
using System.Net;
using System.Net.NetworkInformation;
using System.Net.Sockets;

namespace MeshDrop.Discovery;

internal static class NetworkInterfaceSelector
{
    private static readonly string[] VirtualInterfaceHints =
    [
        "bluetooth",
        "clash",
        "docker",
        "hyper-v",
        "loopback",
        "openvpn",
        "sangfor",
        "singbox",
        "tap",
        "tailscale",
        "tun",
        "venUS sslvpn",
        "virtual",
        "vmware",
        "wintun",
        "wireguard",
        "wsl",
        "zerotier",
    ];

    private static readonly string[] VpnInterfaceHints =
    [
        "anyconnect",
        "fortinet",
        "globalprotect",
        "nebula",
        "netbird",
        "nordlynx",
        "openvpn",
        "pangp",
        "ppp",
        "proton",
        "sangfor",
        "sslvpn",
        "tailscale",
        "tap",
        "tun",
        "vpn",
        "wintun",
        "wireguard",
        "zerotier",
        "zt",
    ];

    private static readonly string[] ExcludedVirtualHints =
    [
        "bluetooth",
        "clash",
        "docker",
        "hyper-v",
        "loopback",
        "mihomo",
        "singbox",
        "vethernet",
        "virtualbox",
        "vmware",
        "wsl",
    ];

    public static IReadOnlyList<NetworkInterface> GetPreferredInterfaces()
    {
        var up = NetworkInterface.GetAllNetworkInterfaces()
            .Where(IsUsable)
            .Select(nic => new ScoredInterface(nic, Score(nic)))
            .Where(x => x.Score > 0)
            .OrderByDescending(x => x.Score)
            .Select(x => x.Interface)
            .ToList();

        var preferred = up.Where(nic => !LooksVirtual(nic)).ToList();
        return preferred.Count > 0 ? preferred : up;
    }

    public static IReadOnlyList<IPAddress> GetPreferredIPv4Addresses()
    {
        return GetPreferredInterfaces()
            .SelectMany(GetIPv4Addresses)
            .Distinct()
            .ToList();
    }

    public static string ResolvePrimaryIPv4()
    {
        return GetPreferredIPv4Addresses().FirstOrDefault()?.ToString() ?? "127.0.0.1";
    }

    /// <summary>
    /// 检测活跃 VPN / 隧道接口的 IPv4 地址（Tailscale / WireGuard / Wintun / ZeroTier / OpenVPN 等），
    /// 自动排除代理 Fake-IP (198.18.0.0/15) 与容器/虚拟机桥接网卡，不要求 SupportsMulticast。
    /// </summary>
    public static IReadOnlyList<IPAddress> GetVpnIPv4Addresses()
    {
        return GetVpnIPv4Subnets()
            .Select(x => x.Address)
            .Distinct()
            .ToList();
    }

    internal static IReadOnlyList<(IPAddress Address, int PrefixLength)> GetVpnIPv4Subnets()
    {
        var results = new List<(IPAddress Address, int PrefixLength)>();
        var seen = new HashSet<IPAddress>();
        try
        {
            foreach (var nic in NetworkInterface.GetAllNetworkInterfaces())
            {
                if (nic.OperationalStatus != OperationalStatus.Up) continue;
                if (nic.NetworkInterfaceType == NetworkInterfaceType.Loopback) continue;
                if (LooksExcludedContainerOrProxy(nic)) continue;

                var isTunnelNic = nic.NetworkInterfaceType is NetworkInterfaceType.Tunnel or NetworkInterfaceType.Ppp
                                  || LooksVpnAdapter(nic);

                IPInterfaceProperties props;
                try { props = nic.GetIPProperties(); }
                catch { continue; }

                foreach (var uni in props.UnicastAddresses)
                {
                    if (uni.Address.AddressFamily != AddressFamily.InterNetwork) continue;
                    if (!IsUsableIPv4(uni.Address)) continue;
                    if (!isTunnelNic && !IsCgnatIPv4(uni.Address)) continue;
                    if (seen.Add(uni.Address))
                    {
                        var prefix = uni.PrefixLength > 0 ? uni.PrefixLength : 24;
                        results.Add((uni.Address, prefix));
                    }
                }
            }
        }
        catch { }
        return results;
    }

    public static bool IsCgnatIPv4(IPAddress address)
    {
        var b = address.GetAddressBytes();
        return b.Length == 4 && b[0] == 100 && (b[1] & 0xC0) == 64;
    }

    public static bool IsRfc1918IPv4(IPAddress address)
    {
        var b = address.GetAddressBytes();
        return b.Length == 4 && (b[0] == 10
            || (b[0] == 172 && b[1] >= 16 && b[1] <= 31)
            || (b[0] == 192 && b[1] == 168));
    }

    public static IEnumerable<NetworkInterface> FilterPreferred(IEnumerable<NetworkInterface> interfaces)
    {
        var selected = interfaces.Where(IsUsable).Where(nic => !LooksVirtual(nic)).ToList();
        if (selected.Count > 0) return selected;
        return interfaces.Where(IsUsable).ToList();
    }

    public static IEnumerable<NetworkInterface> FilterDiscoveryInterfaces(IEnumerable<NetworkInterface> interfaces)
    {
        return interfaces
            .Where(IsUsable)
            .OrderByDescending(Score)
            .ToList();
    }

    private static bool IsUsable(NetworkInterface nic)
    {
        if (nic.OperationalStatus != OperationalStatus.Up) return false;
        if (nic.NetworkInterfaceType == NetworkInterfaceType.Loopback) return false;
        if (!nic.SupportsMulticast) return false;
        return GetIPv4Addresses(nic).Any();
    }

    private static int Score(NetworkInterface nic)
    {
        var ip = nic.GetIPProperties();
        var hasGateway = ip.GatewayAddresses.Any(g => IsUsableIPv4(g.Address));
        var score = hasGateway ? 100 : 10;

        score += nic.NetworkInterfaceType switch
        {
            NetworkInterfaceType.Wireless80211 => 40,
            NetworkInterfaceType.Ethernet => 35,
            NetworkInterfaceType.GigabitEthernet => 35,
            NetworkInterfaceType.FastEthernetFx => 30,
            NetworkInterfaceType.FastEthernetT => 30,
            NetworkInterfaceType.Tunnel => -80,
            _ => 0,
        };

        if (LooksVirtual(nic)) score -= 90;
        return score;
    }

    private static IEnumerable<IPAddress> GetIPv4Addresses(NetworkInterface nic)
    {
        return nic.GetIPProperties().UnicastAddresses
            .Where(addr => addr.Address.AddressFamily == AddressFamily.InterNetwork)
            .Select(addr => addr.Address)
            .Where(IsUsableIPv4);
    }

    internal static bool IsUsableIPv4(IPAddress address)
    {
        if (IPAddress.IsLoopback(address)) return false;
        var bytes = address.GetAddressBytes();
        if (bytes.Length != 4) return false;
        if (bytes[0] == 169 && bytes[1] == 254) return false;
        if (bytes[0] == 0 || bytes[0] == 255) return false;
        // 排除代理 Fake-IP 198.18.0.0/15
        if (bytes[0] == 198 && (bytes[1] == 18 || bytes[1] == 19)) return false;
        return true;
    }

    private static bool LooksVpnAdapter(NetworkInterface nic)
    {
        var text = $"{nic.Name} {nic.Description}".ToLowerInvariant();
        return VpnInterfaceHints.Any(hint => text.Contains(hint, StringComparison.Ordinal));
    }

    private static bool LooksExcludedContainerOrProxy(NetworkInterface nic)
    {
        var text = $"{nic.Name} {nic.Description}".ToLowerInvariant();
        return ExcludedVirtualHints.Any(hint => text.Contains(hint, StringComparison.Ordinal));
    }

    private static bool LooksVirtual(NetworkInterface nic)
    {
        var text = $"{nic.Name} {nic.Description}".ToLowerInvariant();
        return VirtualInterfaceHints.Any(hint => text.Contains(hint.ToLowerInvariant(), StringComparison.Ordinal));
    }

    private sealed record ScoredInterface(NetworkInterface Interface, int Score);
}
