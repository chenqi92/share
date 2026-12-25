const DEFAULT_DISCOVERY_UDP_PORT = 9581
const MIN_SUBNET_PREFIX_LEN = 22

export function isScannablePrivateOrCgnatIpv4(a: number, b: number): boolean {
  if (a === 198 && (b === 18 || b === 19)) return false
  return (
    a === 10 ||
    (a === 172 && b >= 16 && b <= 31) ||
    (a === 192 && b === 168) ||
    (a === 100 && b >= 64 && b <= 127)
  )
}

function parseIpv4Octets(ip: string): [number, number, number, number] | null {
  const parts = ip.split('.')
  if (parts.length !== 4) return null
  const nums = parts.map((p) => (/^\d+$/.test(p) ? Number(p) : -1))
  if (nums.some((n) => n < 0 || n > 255)) return null
  return nums as [number, number, number, number]
}

export function normalizePeerInput(raw: string, invalidMessage = 'Invalid peer'): string {
  let trimmed = raw.trim()
  let hadScheme = false
  const schemeMatch = /^(?:meshdrop|https?|tcp|udp):\/\//i.exec(trimmed)
  if (schemeMatch) {
    trimmed = trimmed.slice(schemeMatch[0].length)
    hadScheme = true
  }
  if (!trimmed) throw new Error(invalidMessage)

  if (!hadScheme && trimmed.includes('/')) {
    const [ipPart, prefixPart, ...rest] = trimmed.split('/')
    const octets = rest.length === 0 ? parseIpv4Octets(ipPart.trim()) : null
    if (octets) {
      if (!/^\d+$/.test(prefixPart.trim())) throw new Error(invalidMessage)
      const prefix = Number(prefixPart.trim())
      if (
        prefix < MIN_SUBNET_PREFIX_LEN ||
        prefix > 32 ||
        !isScannablePrivateOrCgnatIpv4(octets[0], octets[1])
      ) {
        throw new Error(invalidMessage)
      }
      if (prefix === 32) return `${octets[0]}.${octets[1]}.${octets[2]}.${octets[3]}`
      const ipU32 = ((octets[0] << 24) | (octets[1] << 16) | (octets[2] << 8) | octets[3]) >>> 0
      const mask = prefix === 0 ? 0 : (~0 << (32 - prefix)) >>> 0
      const net = (ipU32 & mask) >>> 0
      const na = (net >>> 24) & 0xff
      const nb = (net >>> 16) & 0xff
      const nc = (net >>> 8) & 0xff
      const nd = net & 0xff
      if (!isScannablePrivateOrCgnatIpv4(na, nb)) throw new Error(invalidMessage)
      return `${na}.${nb}.${nc}.${nd}/${prefix}`
    }
  }

  trimmed = trimmed.replace(/\/.*$/, '')
  if (!trimmed) throw new Error(invalidMessage)

  if (trimmed.startsWith('[')) {
    const m = /^\[([a-fA-F0-9:]+)\](?::(\d+))?$/.exec(trimmed)
    if (!m) throw new Error(invalidMessage)
    if (!m[2]) return `[${m[1]}]`
    const port = Number(m[2])
    if (!Number.isInteger(port) || port < 1 || port > 65535) throw new Error(invalidMessage)
    return port === DEFAULT_DISCOVERY_UDP_PORT ? `[${m[1]}]` : `[${m[1]}]:${port}`
  }

  if (!trimmed.includes(':')) {
    const parts = trimmed.split('.')
    if (
      parts.length === 4 &&
      /^\d+$/.test(parts[0]) &&
      /^\d+$/.test(parts[1]) &&
      /^\d+$/.test(parts[2])
    ) {
      const a = Number(parts[0])
      const b = Number(parts[1])
      const c = Number(parts[2])
      if (a <= 255 && b <= 255 && c <= 255) {
        const last = parts[3]
        if (last === '*') {
          if (!isScannablePrivateOrCgnatIpv4(a, b)) throw new Error(invalidMessage)
          return `${a}.${b}.${c}.0/24`
        }
        const rangeMatch = /^(\d+)-(\d+)$/.exec(last)
        if (rangeMatch) {
          const start = Number(rangeMatch[1])
          const end = Number(rangeMatch[2])
          if (!isScannablePrivateOrCgnatIpv4(a, b) || start < 1 || end > 254 || start > end) {
            throw new Error(invalidMessage)
          }
          if (start === end) return `${a}.${b}.${c}.${start}`
          if (start === 1 && end === 254) return `${a}.${b}.${c}.0/24`
          return `${a}.${b}.${c}.${start}-${end}`
        }
        if (last === '0' && isScannablePrivateOrCgnatIpv4(a, b)) {
          return `${a}.${b}.${c}.0/24`
        }
      }
    }
  }

  const m = /^([A-Za-z0-9.-]+)(?::(\d+))?$/.exec(trimmed)
  if (!m) throw new Error(invalidMessage)
  if (!m[2]) return m[1]
  const port = Number(m[2])
  if (!Number.isInteger(port) || port < 1 || port > 65535) {
    throw new Error(invalidMessage)
  }
  return port === DEFAULT_DISCOVERY_UDP_PORT ? m[1] : `${m[1]}:${port}`
}
