import type { ReactNode } from 'react'

interface Props {
  children: ReactNode
  accent?: boolean
  active?: boolean
  size?: number
  title?: string
  disabled?: boolean
  onClick?: () => void
}

export function IconBtn({ children, accent, active, size = 34, title, disabled, onClick }: Props) {
  return (
    <button
      type="button"
      title={title}
      aria-label={title}
      aria-pressed={active}
      disabled={disabled}
      onClick={onClick}
      className={accent ? 'droplet-primary' : 'droplet-pill'}
      style={{
        minWidth: size,
        minHeight: size,
        width: size,
        height: size,
        borderRadius: 9999,
        background: accent
          ? undefined
          : active
            ? 'var(--lime-fill)'
            : undefined,
        color: accent
          ? '#ffffff'
          : active
            ? 'var(--accent)'
            : 'var(--text-mute)',
        borderColor: active && !accent ? 'var(--accent)' : undefined,
        display: 'inline-flex',
        alignItems: 'center',
        justifyContent: 'center',
        opacity: disabled ? 0.45 : 1,
        cursor: disabled ? 'default' : 'pointer',
      }}
    >
      {children}
    </button>
  )
}
