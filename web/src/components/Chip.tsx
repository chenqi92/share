import type { ReactNode } from 'react'

export type ChipTone = 'mute' | 'lime' | 'ink' | 'outline' | 'flame' | 'sky' | 'emerald'

interface Props {
  tone?: ChipTone
  mono?: boolean
  children: ReactNode
}

const toneStyles: Record<ChipTone, { bg: string; fg: string; border: string }> = {
  mute: { bg: 'var(--ink-06)', fg: 'var(--text-mute)', border: 'transparent' },
  lime: { bg: 'var(--lime-fill)', fg: 'var(--accent)', border: 'rgba(14, 165, 233, 0.26)' },
  emerald: { bg: 'var(--emerald-fill)', fg: 'var(--online)', border: 'rgba(16, 185, 129, 0.26)' },
  ink: { bg: 'var(--surface-strong)', fg: 'var(--text)', border: 'var(--glass-border)' },
  outline: { bg: 'var(--surface)', fg: 'var(--text-mute)', border: 'var(--border)' },
  flame: { bg: 'var(--flame-fill)', fg: 'var(--flame)', border: 'rgba(6, 182, 212, 0.26)' },
  sky: { bg: 'var(--sky-fill)', fg: 'var(--sky)', border: 'rgba(99, 102, 241, 0.24)' },
}

export function Chip({ tone = 'mute', mono = false, children }: Props) {
  const s = toneStyles[tone]
  return (
    <span
      style={{
        height: 22,
        display: 'inline-flex',
        alignItems: 'center',
        gap: 4,
        padding: '0 10px',
        borderRadius: 9999,
        background: s.bg,
        color: s.fg,
        border: `1px solid ${s.border}`,
        backdropFilter: 'blur(14px)',
        WebkitBackdropFilter: 'blur(14px)',
        fontFamily: mono ? '"Geist Mono", ui-monospace, Menlo, monospace' : 'Geist, system-ui, sans-serif',
        fontWeight: 600,
        fontSize: 11,
        letterSpacing: mono ? '0.03em' : '-0.005em',
        whiteSpace: 'nowrap',
        lineHeight: 1,
      }}
    >
      {children}
    </span>
  )
}
