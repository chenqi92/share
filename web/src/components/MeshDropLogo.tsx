import { useId } from 'react'

interface Props {
  size?: number
  stroke?: string
  showDot?: boolean
}

export function MeshDropMark({ size = 28, stroke }: Props) {
  const gradId = useId()
  return (
    <svg
      viewBox="0 0 24 24"
      width={size}
      height={size}
      aria-hidden="true"
      style={{ display: 'block', flexShrink: 0 }}
    >
      <defs>
        <linearGradient id={gradId} x1="0" y1="0" x2="1" y2="1">
          <stop offset="0%" stopColor="#38BDF8" />
          <stop offset="100%" stopColor="#0284C7" />
        </linearGradient>
      </defs>
      <circle
        cx="9.2"
        cy="12"
        r="6.2"
        fill="rgba(56, 189, 248, 0.10)"
        stroke={stroke ?? 'currentColor'}
        strokeOpacity="0.82"
        strokeWidth="1.75"
      />
      <circle
        cx="14.8"
        cy="12"
        r="6.2"
        fill="rgba(14, 165, 233, 0.12)"
        stroke={stroke ?? 'var(--accent)'}
        strokeWidth="1.75"
      />
      <circle cx="12" cy="12" r="2.3" fill={`url(#${gradId})`} />
    </svg>
  )
}

export function MeshDropWordmark({ size = 20 }: { size?: number }) {
  return (
    <span
      className="font-display inline-flex items-baseline"
      style={{
        fontWeight: 700,
        letterSpacing: '-0.025em',
        fontSize: size,
        lineHeight: 1,
        color: 'var(--text)',
      }}
    >
      MeshDrop
      <span
        style={{
          display: 'inline-block',
          width: Math.max(5, size * 0.22),
          height: Math.max(5, size * 0.22),
          marginLeft: size * 0.08,
          marginBottom: size * 0.04,
          borderRadius: '9999px',
          background: 'linear-gradient(135deg, #38BDF8 0%, #0284C7 100%)',
          boxShadow: '0 0 8px rgba(14, 165, 233, 0.45)',
        }}
      />
    </span>
  )
}

export function MeshDropLockup({ size = 26 }: { size?: number }) {
  return (
    <div className="inline-flex items-center gap-2.5" style={{ color: 'var(--text)' }}>
      <MeshDropMark size={size} />
      <MeshDropWordmark size={Math.round(size * 0.76)} />
    </div>
  )
}
