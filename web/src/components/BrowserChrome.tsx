import type { ReactNode } from 'react'

interface Props {
  url: string
  hint?: string
  children: ReactNode
}

export function BrowserChrome({ url, hint, children }: Props) {
  return (
    <div
      className="water-droplet"
      style={{
        width: '100%',
        height: '100%',
        borderRadius: 22,
        overflow: 'hidden',
        display: 'flex',
        flexDirection: 'column',
      }}
    >
      <div
        style={{
          height: 38,
          display: 'flex',
          alignItems: 'center',
          gap: 10,
          padding: '0 14px',
          borderBottom: '1px solid var(--border)',
          flexShrink: 0,
        }}
      >
        <div style={{ display: 'flex', gap: 6, flexShrink: 0 }}>
          {['#FF5F57', '#FEBC2E', '#28C840'].map((c) => (
            <span key={c} style={{ width: 11, height: 11, borderRadius: '50%', background: c }} />
          ))}
        </div>
        <div
          className="droplet-pill"
          style={{
            flex: 1,
            maxWidth: 520,
            margin: '0 auto',
            height: 24,
            padding: '0 12px',
            display: 'flex',
            alignItems: 'center',
            justifyContent: 'center',
            gap: 6,
            fontFamily: '"Geist Mono", monospace',
            fontSize: 11,
            color: 'var(--text-mute)',
          }}
        >
          <span style={{ color: 'var(--online)' }}>●</span>
          <span className="truncate" style={{ color: 'var(--text)' }}>{url}</span>
          {hint && <span style={{ color: 'var(--text-faint)' }}>· {hint}</span>}
        </div>
      </div>
      <div style={{ flex: 1, position: 'relative', overflow: 'hidden', minHeight: 0 }}>{children}</div>
    </div>
  )
}
