import { useTranslation } from 'react-i18next'

interface Props {
  upBars: number[]
  downBars: number[]
  height?: number
}

export function SpeedChart({ upBars, downBars, height = 84 }: Props) {
  const { t } = useTranslation()
  const count = Math.max(upBars.length, downBars.length, 1)
  const bars = Array.from({ length: count }, (_, i) => ({
    up: upBars[i] ?? 0,
    down: downBars[i] ?? 0,
  }))
  const peakUp = Math.max(...bars.map((b) => b.up), 0)
  const peakDown = Math.max(...bars.map((b) => b.down), 0)
  const max = Math.max(peakUp, peakDown, 1)

  return (
    <div
      className="water-droplet"
      style={{
        display: 'flex',
        flexDirection: 'column',
        gap: 12,
        padding: '16px 20px',
        borderRadius: 22,
      }}
    >
      <div className="flex items-center justify-between gap-3">
        <div className="font-display" style={{ fontSize: 13.5, fontWeight: 700, letterSpacing: '-0.01em' }}>
          {t('speedChart.title')}
        </div>
        <div
          className="flex items-center gap-4"
          style={{
            fontFamily: '"Geist Mono", monospace',
            fontSize: 11,
            color: 'var(--text-mute)',
          }}
        >
          <span style={{ display: 'inline-flex', alignItems: 'center', gap: 6 }}>
            <span style={{ width: 8, height: 8, background: 'var(--accent)', borderRadius: 9999 }} />
            {t('speedChart.peakUp', { value: formatBps(peakUp) })}
          </span>
          <span style={{ display: 'inline-flex', alignItems: 'center', gap: 6 }}>
            <span style={{ width: 8, height: 8, background: 'var(--sky)', borderRadius: 9999 }} />
            {t('speedChart.peakDown', { value: formatBps(peakDown) })}
          </span>
        </div>
      </div>

      <div style={{ display: 'flex', alignItems: 'flex-end', gap: 4, height }}>
        {bars.map(({ up, down }, i) => (
          <div
            key={i}
            style={{
              flex: 1,
              display: 'flex',
              flexDirection: 'column',
              justifyContent: 'flex-end',
              height: '100%',
              gap: 2,
              minWidth: 0,
            }}
          >
            <div
              style={{
                height: `${Math.max(up > 0 ? 4 : 0, (up / max) * 56)}%`,
                background: 'var(--accent)',
                borderRadius: 9999,
                opacity: 0.9,
              }}
            />
            <div
              style={{
                height: `${Math.max(down > 0 ? 4 : 0, (down / max) * 56)}%`,
                background: 'var(--sky)',
                borderRadius: 9999,
                opacity: 0.85,
              }}
            />
          </div>
        ))}
      </div>
    </div>
  )
}

function formatBps(bps: number): string {
  if (!bps || bps <= 1) return '0 B/s'
  if (bps < 1024) return `${Math.round(bps)} B/s`
  if (bps < 1024 * 1024) return `${(bps / 1024).toFixed(1)} KB/s`
  return `${(bps / 1024 / 1024).toFixed(1)} MB/s`
}
