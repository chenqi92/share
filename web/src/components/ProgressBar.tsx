import type { TransferState } from '../lib/mockData'

interface Props {
  value: number
  state?: TransferState
  height?: number
}

const stateBg: Record<TransferState, string> = {
  sending: 'linear-gradient(90deg, #0284C7 0%, #38BDF8 100%)',
  receiving: 'linear-gradient(90deg, #4F46E5 0%, #38BDF8 100%)',
  done: 'var(--online)',
  failed: 'var(--error)',
  queued: 'var(--text-faint)',
}

export function ProgressBar({ value, state = 'sending', height = 5 }: Props) {
  return (
    <div
      style={{
        height,
        background: 'var(--ink-06)',
        borderRadius: 9999,
        overflow: 'hidden',
      }}
    >
      <div
        style={{
          width: `${Math.max(0, Math.min(100, value))}%`,
          height: '100%',
          borderRadius: 9999,
          background: stateBg[state],
          transition: 'width 240ms cubic-bezier(.32,.72,.21,1)',
        }}
      />
    </div>
  )
}
