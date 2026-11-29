import { useTranslation } from 'react-i18next'
import type { TFunction } from 'i18next'
import type { TransferRow as Row } from '../lib/mockData'
import { FileCard } from './FileCard'
import { ProgressBar } from './ProgressBar'

interface Props {
  row: Row
  onCancel?: () => void
  onRetry?: () => void
}

function stateVisual(state: Row['state'], t: TFunction): { label: string; symbol: string; color: string } {
  switch (state) {
    case 'sending':
      return { label: t('transfer.state.sending'), symbol: '↑', color: 'var(--accent)' }
    case 'receiving':
      return { label: t('transfer.state.receiving'), symbol: '↓', color: 'var(--sky)' }
    case 'done':
      return { label: t('transfer.state.done'), symbol: '✓', color: 'var(--online)' }
    case 'failed':
      return { label: t('transfer.state.failed'), symbol: '×', color: 'var(--error)' }
    case 'queued':
    default:
      return { label: t('transfer.state.queued'), symbol: '·', color: 'var(--text-faint)' }
  }
}

export function TransferRow({ row, onCancel, onRetry }: Props) {
  const { t } = useTranslation()
  const s = stateVisual(row.state, t)
  const isActive = row.state === 'sending' || row.state === 'receiving' || row.state === 'queued'
  const isFailed = row.state === 'failed'

  return (
    <div
      className="water-droplet"
      style={{
        padding: '14px 18px',
        borderRadius: 20,
        display: 'flex',
        flexDirection: 'column',
        gap: 10,
      }}
    >
      <div className="flex items-center gap-3">
        <FileCard ext={row.ext} name={row.name} size={row.size} meta={`${row.from} → ${row.to}`} />
        <div
          style={{
            color: s.color,
            fontSize: 12,
            fontWeight: 600,
            whiteSpace: 'nowrap',
            display: 'inline-flex',
            alignItems: 'center',
            gap: 4,
          }}
        >
          <span>{s.symbol}</span>
          <span>{s.label}</span>
        </div>
        {isActive && onCancel && (
          <button
            type="button"
            onClick={onCancel}
            className="droplet-pill"
            style={{
              padding: '5px 12px',
              color: 'var(--text-mute)',
              fontSize: 11.5,
              fontWeight: 600,
            }}
          >
            {t('transfer.cancel')}
          </button>
        )}
        {isFailed && onRetry && (
          <button
            type="button"
            onClick={onRetry}
            className="droplet-primary"
            style={{
              padding: '5px 12px',
              borderRadius: 9999,
              fontSize: 11.5,
              fontWeight: 600,
            }}
          >
            {t('transfer.retry')}
          </button>
        )}
      </div>

      {row.statusDetail && (
        <p role="status" style={{ margin: 0, color: isFailed ? 'var(--error)' : 'var(--text-mute)', fontSize: 12.5 }}>
          {row.statusDetail}
        </p>
      )}

      <ProgressBar value={row.progress} state={row.state} />

      <div
        className="flex items-center justify-between"
        style={{
          fontFamily: '"Geist Mono", monospace',
          fontSize: 11,
          color: 'var(--text-faint)',
        }}
      >
        <span style={{ color: 'var(--text-mute)' }}>{row.progress}%</span>
        <span>
          {row.speed ? `${row.speed}` : ''}
          {row.speed && row.eta ? ' · ' : ''}
          {row.eta ? `${row.eta}` : row.state === 'queued' ? t('transfer.waitingToSend') : ''}
        </span>
      </div>
    </div>
  )
}
