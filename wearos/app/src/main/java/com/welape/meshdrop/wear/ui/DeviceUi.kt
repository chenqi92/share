package com.welape.meshdrop.wear.ui

import androidx.compose.ui.graphics.Color
import com.welape.meshdrop.wear.bridge.Device

/**
 * UI 用的设备视图，把 [Device] 协议字段映射成圆屏 radar 上能用的几何/颜色。
 */
data class DeviceUi(
    val id: String,
    val name: String,
    val initials: String,
    val color: Color,
    val angleDeg: Float,
    val dist: Float,
    val kindLabel: String,
    val ip: String = "",
    val isVpn: Boolean = false,
)

private val deviceColors = listOf(
    Color(0xFFBAE6FD),
    Color(0xFFA7F3D0),
    Color(0xFFC7D2FE),
    Color(0xFF99F6E4),
    Color(0xFFDDD6FE),
    Color(0xFF7DD3FC),
    Color(0xFF6EE7B7),
    Color(0xFFA5B4FC),
)

private fun Device.initials(): String {
    val name = displayName.ifBlank { id }
    val parts = name.trim().split(Regex("\\s+")).filter { it.isNotEmpty() }
    return when {
        parts.size >= 2 -> (parts[0].take(1) + parts[1].take(1)).uppercase()
        parts.size == 1 -> parts[0].take(2).uppercase()
        else -> "?"
    }
}

private fun Device.kindLabel(): String = when (kind.lowercase()) {
    "mac" -> "macOS"
    "ios" -> "iOS"
    "ipad" -> "iPadOS"
    "android" -> "Android"
    "win" -> "Windows"
    "linux" -> "Linux"
    "tv" -> "tvOS"
    "vision" -> "visionOS"
    "watch" -> "watchOS"
    "wear" -> "Wear OS"
    "web" -> "Web"
    else -> kind
}

fun List<Device>.toUi(): List<DeviceUi> {
    val total = size.coerceAtLeast(1)
    return mapIndexed { idx, d ->
        val angle = (360f * idx / total + d.id.stableSeed() % 30) % 360f
        val dist = 0.40f + ((d.id.stableSeed() / 7) % 50) / 100f  // 0.40 ~ 0.89
        DeviceUi(
            id = d.id,
            name = d.displayName.ifBlank { d.id },
            initials = d.initials(),
            color = deviceColors[(d.id.stableSeed() % deviceColors.size).toInt()],
            angleDeg = angle,
            dist = dist,
            kindLabel = d.kindLabel(),
            ip = d.ip,
            isVpn = isLikelyVpnAddress(d.ip),
        )
    }
}

internal fun isLikelyVpnAddress(ip: String): Boolean {
    val parts = ip.trim().split('.')
    if (parts.size != 4) return false
    val b0 = parts[0].toIntOrNull() ?: return false
    val b1 = parts[1].toIntOrNull() ?: return false
    if (b0 == 198 && (b1 == 18 || b1 == 19)) return false
    return (b0 == 100 && b1 in 64..127) || b0 == 10
}

private fun String.stableSeed(): Long {
    var h = 0L
    // 用位掩码把符号位清掉，避免 abs(Long.MIN_VALUE) 仍为负导致索引越界
    for (c in this) h = (h * 31 + c.code) and 0x7FFFFFFFFFFFFFFFL
    return h
}
