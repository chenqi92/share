using System.Net;
using Makaretu.Dns;
using MeshDrop.Discovery;
using Xunit;

namespace MeshDrop.Transport.Tests;

public class DiscoveryTests
{
    private static readonly DateTimeOffset Now = DateTimeOffset.UtcNow;
    private static readonly IPEndPoint Remote = new(IPAddress.Parse("192.168.1.20"), 5353);
    private const string Id = "11111111111111111111111111111111";
    private const string Instance = Id + "._meshdrop._tcp.local";
    private const string Host = "iphone.local";
    private static ResourceRecord[] PeerRecords() =>
    [
        new PTRRecord { Name = "_meshdrop._tcp.local", DomainName = Instance, TTL = TimeSpan.FromSeconds(90) },
        new SRVRecord { Name = Instance, Target = Host, Port = 5000, TTL = TimeSpan.FromSeconds(90) },
        new TXTRecord { Name = Instance, TTL = TimeSpan.FromSeconds(90), Strings =
            { "v=1", "id=" + Id, "name=aVBob25l", "os=ios", "fp=" + Id, "port=5000" } },
        new AAAARecord { Name = Host, Address = IPAddress.Parse("fe80::1234"), TTL = TimeSpan.FromSeconds(90) },
        new ARecord { Name = Host, Address = Remote.Address, TTL = TimeSpan.FromSeconds(90) }
    ];
    private static Message Answer(params ResourceRecord[] records)
    {
        var message = new Message();
        foreach (var record in records) message.Answers.Add(record);
        return message;
    }

    [Fact]
    public void SplitBonjourAnswersResolveSrvTargetAndPreferIPv4()
    {
        var cache = new MdnsDeviceCache();
        var records = PeerRecords();
        cache.Update(Answer(records[0]), Remote, Now);
        Assert.Empty(cache.Snapshot("self", Now));
        Assert.Contains(cache.MissingQuestions(), q => q.Type == DnsType.SRV);
        // An unrelated host must not become the peer endpoint.
        cache.Update(Answer(new ARecord { Name = "unrelated.local", Address = IPAddress.Parse("10.0.0.9") }), Remote, Now);
        foreach (var record in records.Skip(1)) cache.Update(Answer(record), Remote, Now);
        var peer = Assert.Single(cache.Snapshot("self", Now));
        Assert.Equal("192.168.1.20", peer.Host);
        Assert.Equal("iPhone", peer.Name);
        Assert.Empty(cache.MissingQuestions());
    }

    [Fact]
    public void AdditionalRecordsAndMultipleInstancesRemainIndependent()
    {
        var cache = new MdnsDeviceCache();
        var records = PeerRecords();
        var message = Answer(records[0]);
        foreach (var r in records.Skip(1)) message.AdditionalRecords.Add(r);
        message.Answers.Add(new PTRRecord { Name = "_other._tcp.local", DomainName = "ignored._other._tcp.local" });
        cache.Update(message, Remote, Now);
        Assert.Single(cache.Snapshot("self", Now));
        Assert.Empty(cache.Snapshot(Id, Now));
    }

    [Fact]
    public void GoodbyeAndExpirationRemovePeer()
    {
        var cache = new MdnsDeviceCache();
        cache.Update(Answer(PeerRecords()), Remote, Now);
        Assert.Single(cache.Snapshot("self", Now));
        cache.Update(Answer(new PTRRecord { Name = "_meshdrop._tcp.local", DomainName = Instance, TTL = TimeSpan.Zero }), Remote, Now);
        Assert.Empty(cache.Snapshot("self", Now));
        cache.Update(Answer(PeerRecords()), Remote, Now);
        Assert.Empty(cache.Snapshot("self", Now.AddSeconds(91)));
    }

    [Fact]
    public void LinkLocalIPv6RequiresScope()
    {
        var records = PeerRecords().Where(r => r is not ARecord).ToArray();
        var cache = new MdnsDeviceCache();
        cache.Update(Answer(records), Remote, Now);
        Assert.Empty(cache.Snapshot("self", Now));
        cache.Update(Answer(records), new IPEndPoint(IPAddress.Parse("fe80::5678%7"), 5353), Now);
        Assert.Equal("fe80::1234%7", Assert.Single(cache.Snapshot("self", Now)).Host);
    }

    [Fact]
    public void PortMismatchDoesNotPublishPeer()
    {
        var records = PeerRecords();
        ((SRVRecord)records[1]).Port = 9999;
        var cache = new MdnsDeviceCache();
        cache.Update(Answer(records), Remote, Now);
        Assert.Empty(cache.Snapshot("self", Now));
    }

    [Fact]
    public void CrossSubnetEntriesNormalizeExpandAndMatch()
    {
        Assert.Equal("192.168.50.0/24", VpnUnicastDiscovery.NormalizePeerEntry("192.168.50.0/24"));
        Assert.Equal("192.168.50.0/24", VpnUnicastDiscovery.NormalizePeerEntry("192.168.50.20/24"));
        Assert.Equal("192.168.50.20", VpnUnicastDiscovery.NormalizePeerEntry("192.168.50.20/32"));
        Assert.Equal("192.168.50.0/24", VpnUnicastDiscovery.NormalizePeerEntry("192.168.50.0"));
        Assert.Equal("192.168.50.0/24", VpnUnicastDiscovery.NormalizePeerEntry("192.168.50.*"));
        Assert.Equal("192.168.50.0/24", VpnUnicastDiscovery.NormalizePeerEntry("192.168.50.1-254"));
        Assert.Equal("192.168.100.10-20", VpnUnicastDiscovery.NormalizePeerEntry("192.168.100.10-20"));
        Assert.Equal("mac.tail.ts.net", VpnUnicastDiscovery.NormalizePeerEntry("http://mac.tail.ts.net:9581/path"));
        Assert.Null(VpnUnicastDiscovery.NormalizePeerEntry("8.8.8.0/24"));
        Assert.Null(VpnUnicastDiscovery.NormalizePeerEntry("10.0.0.0/16"));

        var slash24 = VpnUnicastDiscovery.ExpandPeerEntryIPv4Addresses("192.168.50.0/24");
        Assert.NotNull(slash24);
        Assert.Equal(254, slash24!.Count);

        var range = VpnUnicastDiscovery.ExpandPeerEntryIPv4Addresses("192.168.100.10-20");
        Assert.NotNull(range);
        Assert.Equal(11, range!.Count);

        Assert.True(VpnUnicastDiscovery.EntryMatchesHost("192.168.50.0/24", "192.168.50.20"));
        Assert.False(VpnUnicastDiscovery.EntryMatchesHost("192.168.50.0/24", "192.168.100.5"));
    }

    [Fact]
    public async Task UnicastUdpDiscoveryFindsPeersBidirectionally()
    {
        int FreeUdpPort()
        {
            using var s = new System.Net.Sockets.UdpClient(new IPEndPoint(IPAddress.Loopback, 0));
            return ((IPEndPoint)s.Client.LocalEndPoint!).Port;
        }

        var portA = (ushort)FreeUdpPort();
        var portB = (ushort)FreeUdpPort();
        var tmpDir = Path.Combine(Path.GetTempPath(), "mdsd-win-test-" + Guid.NewGuid().ToString("N"));
        Directory.CreateDirectory(tmpDir);
        try
        {
            var idA = new MeshDrop.Models.Identity(Guid.NewGuid().ToString("N"), NSec.Cryptography.Key.Create(NSec.Cryptography.SignatureAlgorithm.Ed25519));
            var idB = new MeshDrop.Models.Identity(Guid.NewGuid().ToString("N"), NSec.Cryptography.Key.Create(NSec.Cryptography.SignatureAlgorithm.Ed25519));
            using var nodeA = new VpnUnicastDiscovery(idA, "Wired-PC", "Win11", Path.Combine(tmpDir, "a.json"), portA);
            using var nodeB = new VpnUnicastDiscovery(idB, "WiFi-Phone", "Win11", Path.Combine(tmpDir, "b.json"), portB);

            var foundByB = new TaskCompletionSource<MeshDrop.Models.Device>(TaskCreationOptions.RunContinuationsAsynchronously);
            var foundByA = new TaskCompletionSource<MeshDrop.Models.Device>(TaskCreationOptions.RunContinuationsAsynchronously);

            nodeB.DevicesChanged += list =>
            {
                var hit = list.FirstOrDefault(d => d.Id == idA.Id);
                if (hit is not null) foundByB.TrySetResult(hit);
            };
            nodeA.DevicesChanged += list =>
            {
                var hit = list.FirstOrDefault(d => d.Id == idB.Id);
                if (hit is not null) foundByA.TrySetResult(hit);
            };

            nodeA.Start(9580);
            nodeB.Start(9582);
            Assert.True(nodeB.AddPeer($"127.0.0.1:{portA}"));

            var devA = await foundByB.Task.WaitAsync(TimeSpan.FromSeconds(4));
            var devB = await foundByA.Task.WaitAsync(TimeSpan.FromSeconds(4));
            Assert.Equal("Wired-PC", devA.Name);
            Assert.Equal("WiFi-Phone", devB.Name);
        }
        finally
        {
            try { Directory.Delete(tmpDir, recursive: true); } catch { }
        }
    }
}
