interface Props {
  initials: string
  color: string
  size?: number
  ring?: 'lime' | 'flame' | 'sky' | 'online' | 'none'
}

export function Avatar({ initials, color, size = 34, ring = 'none' }: Props) {
  const ringColor =
    ring === 'online' ? 'var(--online)' :
    ring === 'lime' ? 'var(--accent)' :
    ring === 'flame' ? 'var(--flame)' :
    ring === 'sky' ? 'var(--sky)' : 'transparent'

  return (
    <div
      style={{
        width: size,
        height: size,
        borderRadius: '50%',
        background: `radial-gradient(circle at 30% 24%, rgba(255,255,255,0.72) 0%, transparent 55%), ${color}`,
        color: '#08182B',
        display: 'inline-flex',
        alignItems: 'center',
        justifyContent: 'center',
        fontFamily: '"Space Grotesk", system-ui, sans-serif',
        fontWeight: 700,
        fontSize: Math.round(size * 0.39),
        letterSpacing: '-0.02em',
        border: '1px solid rgba(255, 255, 255, 0.65)',
        boxShadow:
          ring !== 'none'
            ? `inset 0 1px 1px rgba(255,255,255,0.8), 0 0 0 2px ${ringColor}, 0 4px 12px rgba(14, 65, 115, 0.16)`
            : 'inset 0 1px 1px rgba(255,255,255,0.8), 0 4px 10px rgba(14, 65, 115, 0.12)',
        flexShrink: 0,
        userSelect: 'none',
      }}
    >
      {initials}
    </div>
  )
}
