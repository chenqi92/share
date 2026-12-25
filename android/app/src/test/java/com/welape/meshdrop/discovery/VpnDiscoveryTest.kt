package com.welape.meshdrop.discovery

import com.welape.meshdrop.data.Device
import com.welape.meshdrop.data.DeviceOS
import com.welape.meshdrop.data.Identity
import com.welape.meshdrop.data.IdentityStore
import com.welape.meshdrop.transport.ShareEngine
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

class VpnDiscoveryTest {

    private fun ipv4(a: Int, b: Int, c: Int, d: Int): ByteArray =
        byteArrayOf(a.toByte(), b.toByte(), c.toByte(), d.toByte())

    @Test
    fun detectsTunnelInterfacesAndTailscaleCgnat() {
        assertTrue(VpnDiscovery.isVpnInterfaceOrAddress("tun0", ipv4(10, 8, 0, 2)))
        assertTrue(VpnDiscovery.isVpnInterfaceOrAddress("wg0", ipv4(10, 0, 0, 5)))
        assertTrue(VpnDiscovery.isVpnInterfaceOrAddress("tailscale0", ipv4(100, 95, 12, 8)))
        assertTrue(VpnDiscovery.isVpnInterfaceOrAddress("zt4a2b", ipv4(192, 168, 192, 14)))
        assertTrue(VpnDiscovery.isVpnInterfaceOrAddress("ppp0", ipv4(172, 16, 1, 9)))
        assertTrue(VpnDiscovery.isVpnInterfaceOrAddress("utun3", ipv4(100, 64, 1, 1)))
        // CGNAT 100.64.0.0/10 even on generic interface name
        assertTrue(VpnDiscovery.isVpnInterfaceOrAddress("eth1", ipv4(100, 127, 255, 10)))
    }

    @Test
    fun excludesBenchmarkFakeIpAndPlainLan() {
        // 198.18.0.0/15 must be excluded even on tun0
        assertFalse(VpnDiscovery.isVpnInterfaceOrAddress("tun0", ipv4(198, 18, 0, 1)))
        assertFalse(VpnDiscovery.isVpnInterfaceOrAddress("utun2", ipv4(198, 19, 12, 34)))
        // Plain Wi-Fi / LAN is not VPN
        assertFalse(VpnDiscovery.isVpnInterfaceOrAddress("wlan0", ipv4(192, 168, 1, 42)))
        // Outside 100.64.0.0/10 (e.g. 100.63.x.x or 100.128.x.x) on non-tunnel
        assertFalse(VpnDiscovery.isVpnInterfaceOrAddress("wlan0", ipv4(100, 63, 255, 1)))
        assertFalse(VpnDiscovery.isVpnInterfaceOrAddress("wlan0", ipv4(100, 128, 0, 1)))
    }

    @Test
    fun parsesAndNormalizesPeerEndpoints() {
        assertEquals("100.80.1.2" to 9581, VpnDiscovery.parsePeerEndpoint("100.80.1.2"))
        assertEquals("100.80.1.2" to 9581, VpnDiscovery.parsePeerEndpoint(" 100.80.1.2:9581 "))
        assertEquals("10.8.0.4" to 9580, VpnDiscovery.parsePeerEndpoint("10.8.0.4:9580"))
        assertEquals("100.80.1.2", VpnDiscovery.normalizePeerEndpoint("100.80.1.2:9581"))
        assertEquals("10.8.0.4:9580", VpnDiscovery.normalizePeerEndpoint("10.8.0.4:9580"))
        assertEquals("192.168.50.0/24", VpnDiscovery.normalizePeerEndpoint("192.168.50.0/24"))
        assertEquals("192.168.50.0/24", VpnDiscovery.normalizePeerEndpoint("192.168.50.20/24"))
        assertEquals("192.168.50.20", VpnDiscovery.normalizePeerEndpoint("192.168.50.20/32"))
        assertEquals("192.168.50.0/24", VpnDiscovery.normalizePeerEndpoint("192.168.50.0"))
        assertEquals("192.168.50.0/24", VpnDiscovery.normalizePeerEndpoint("192.168.50.*"))
        assertEquals("192.168.50.0/24", VpnDiscovery.normalizePeerEndpoint("192.168.50.1-254"))
        assertEquals("192.168.100.10-20", VpnDiscovery.normalizePeerEndpoint("192.168.100.10-20"))
        assertEquals("mac.tail.ts.net", VpnDiscovery.normalizePeerEndpoint("http://mac.tail.ts.net:9581/path"))
        assertNull(VpnDiscovery.normalizePeerEndpoint("8.8.8.0/24"))
        assertNull(VpnDiscovery.normalizePeerEndpoint("10.0.0.0/16"))
        assertEquals(254, VpnDiscovery.expandPeerIpv4Literals("192.168.50.0/24")?.size)
        assertEquals(11, VpnDiscovery.expandPeerIpv4Literals("192.168.100.10-20")?.size)
        assertTrue(VpnDiscovery.entryMatchesHost("192.168.50.0/24", "192.168.50.20"))
        assertFalse(VpnDiscovery.entryMatchesHost("192.168.50.0/24", "192.168.100.5"))
        assertNull(VpnDiscovery.parsePeerEndpoint(""))
        assertNull(VpnDiscovery.parsePeerEndpoint("10.8.0.4:99999"))
    }

    @Test
    fun wireReplyEncodesAndDecodesCrossPlatform() {
        val kp = IdentityStore.generate()
        val fp = IdentityStore.computeFingerprint(kp.public)
        val id = "0123456789abcdef0123456789abcdef"
        val identity = Identity(id = id, keyPair = kp, fingerprint = fp)

        val bytes = VpnDiscovery.encodeReplyBytes(
            identity = identity,
            displayName = "Pixel 9 Pro",
            model = "Google Pixel 9 Pro",
            listenPort = 9580,
        )
        val wire = String(bytes, Charsets.UTF_8)
        assertTrue(wire.contains("\"m\":\"MDSD1!\""))
        assertTrue(wire.contains("\"os\":\"android\""))
        assertTrue(wire.contains("\"port\":9580"))

        val decoded = VpnDiscovery.decodeReplyToDevice(
            raw = wire,
            senderHost = "100.90.10.5",
            selfId = "ffffffffffffffffffffffffffffffff",
            selfFp = "eeeeeeeeeeeeeeeeeeeeeeeeeeeeeeee",
        )
        assertNotNull(decoded)
        assertEquals(id, decoded!!.id)
        assertEquals("Pixel 9 Pro", decoded.name)
        assertEquals(DeviceOS.ANDROID, decoded.os)
        assertEquals(9580, decoded.port)
        assertEquals("100.90.10.5", decoded.host)
        assertTrue(decoded.isVpn)

        // Self-reply must be ignored
        assertNull(
            VpnDiscovery.decodeReplyToDevice(
                raw = wire,
                senderHost = "100.90.10.5",
                selfId = id,
                selfFp = fp,
            )
        )
    }

    @Test
    fun mergesLanAndVpnDevicesWithoutDuplicates() {
        val lanPeer = Device(
            id = "11111111111111111111111111111111",
            name = "MacBook Pro",
            os = DeviceOS.MACOS,
            model = "Mac15,6",
            fingerprint = "aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa",
            port = 9580,
            host = "192.168.1.18",
            isVpn = false,
        )
        val samePeerVpn = lanPeer.copy(host = "100.88.1.18", isVpn = true)
        val remoteVpnPeer = Device(
            id = "22222222222222222222222222222222",
            name = "Linux Workstation",
            os = DeviceOS.LINUX,
            model = "Ubuntu",
            fingerprint = "bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb",
            port = 9580,
            host = "100.88.1.99",
            isVpn = true,
        )

        val merged = ShareEngine.mergeDiscoveredDevices(
            lanList = listOf(lanPeer),
            vpnList = listOf(samePeerVpn, remoteVpnPeer),
        )
        assertEquals(2, merged.size)
        val mac = merged.first { it.id == lanPeer.id }
        assertEquals("192.168.1.18", mac.host)
        assertFalse(mac.isVpn)
        val linux = merged.first { it.id == remoteVpnPeer.id }
        assertEquals("100.88.1.99", linux.host)
        assertTrue(linux.isVpn)
    }
}
