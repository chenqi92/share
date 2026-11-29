import { useState } from 'react'
import { Trans, useTranslation } from 'react-i18next'
import { Chip } from '../components/Chip'
import { SpeedChart } from '../components/SpeedChart'
import { StatusBar } from '../components/StatusBar'
import { TransferRow } from '../components/TransferRow'
import {
  MESHDROP_DOWNLOAD_BARS,
  MESHDROP_TRANSFERS,
  MESHDROP_UPLOAD_BARS,
} from '../lib/mockData'
import { useEngine } from '../hooks/useEngine'
import { formatBytes } from '../lib/format'
import { HistoryPage } from './HistoryPage'

const FILTERS = ['all', 'send', 'recv', 'done', 'fail'] as const
type FilterKey = (typeof FILTERS)[number]

export function TransferPage({ embedded = false }: { embedded?: boolean }) {
  const { t } = useTranslation()
  const [filter, setFilter] = useState<FilterKey>('all')
  const [tab, setTab] = useState<'queue' | 'history'>('queue')
  const devices = useEngine((s) => s.devices)
  const me = useEngine((s) => s.me)
  const transfers = useEngine((s) => s.transfers)
  const mode = useEngine((s) => s.mode)
  const conn = useEngine((s) => s.conn)
  const cancelTransfer = useEngine((s) => s.cancelTransfer)
  const retryTransfer = useEngine((s) => s.retryTransfer)
  const uploadBars = useEngine((s) => s.uploadBars)
  const downBars = useEngine((s) => s.downBars)

  const peerCount = devices.filter((d) => d.online).length
  const source = transfers.length || mode === 'live' ? transfers : MESHDROP_TRANSFERS
  const idleBars = Array.from({ length: 24 }, () => 0)
  const chartUp = mode === 'live' ? (uploadBars.length ? uploadBars : idleBars) : MESHDROP_UPLOAD_BARS
  const chartDown = mode === 'live' ? (downBars.length ? downBars : idleBars) : MESHDROP_DOWNLOAD_BARS

  const rows = source.filter((r) => {
    if (filter === 'send') return r.state === 'sending' || r.state === 'queued'
    if (filter === 'recv') return r.state === 'receiving'
    if (filter === 'done') return r.state === 'done'
    if (filter === 'fail') return r.state === 'failed'
    return true
  })

  const inProgressCount = source.filter((tr) => tr.state === 'sending' || tr.state === 'receiving').length
  const doneCount = source.filter((tr) => tr.state === 'done').length
  const totalCount = source.length
  const uploadBps = source.reduce((s, tr) => (tr.state === 'sending' && tr.from === '我') ? s + (tr.speedBps ?? 0) : s, 0)
  const downloadBps = source.reduce((s, tr) => (tr.state === 'receiving' && tr.to === '我') ? s + (tr.speedBps ?? 0) : s, 0)
  const sessionTotalBytes = source.reduce((s, tr) => s + (tr.totalBytes ?? 0), 0)

  if (embedded && tab === 'history') {
    return (
      <div style={{ height: '100%', display: 'flex', flexDirection: 'column', minHeight: 0 }}>
        <div style={{ padding: '16px 24px 0', display: 'flex', gap: 6 }}>
          <button
            type="button"
            onClick={() => setTab('queue')}
            className="droplet-pill"
            style={{ padding: '6px 14px', fontSize: 12, fontWeight: 600, color: 'var(--text-mute)' }}
          >
            {t('transfer.eyebrow')}
          </button>
          <button
            type="button"
            onClick={() => setTab('history')}
            className="droplet-primary"
            style={{ padding: '6px 14px', borderRadius: 9999, fontSize: 12, fontWeight: 600 }}
          >
            {t('history.eyebrow')}
          </button>
        </div>
        <div style={{ flex: 1, minHeight: 0 }}>
          <HistoryPage embedded />
        </div>
      </div>
    )
  }

  return (
    <div style={{ height: '100%', display: 'flex', flexDirection: 'column', minHeight: 0 }}>
      {embedded && (
        <div style={{ padding: '16px 24px 0', display: 'flex', gap: 6 }}>
          <button
            type="button"
            onClick={() => setTab('queue')}
            className="droplet-primary"
            style={{ padding: '6px 14px', borderRadius: 9999, fontSize: 12, fontWeight: 600 }}
          >
            {t('transfer.eyebrow')}
          </button>
          <button
            type="button"
            onClick={() => setTab('history')}
            className="droplet-pill"
            style={{ padding: '6px 14px', fontSize: 12, fontWeight: 600, color: 'var(--text-mute)' }}
          >
            {t('history.eyebrow')}
          </button>
        </div>
      )}

      <div
        className="scroll-thin"
        style={{
          flex: 1,
          overflowY: 'auto',
          padding: embedded ? '16px 24px 24px' : '24px 28px',
          display: 'flex',
          flexDirection: 'column',
          gap: 16,
        }}
      >
        <header className="flex items-center justify-between flex-wrap gap-3">
          <h1 className="font-display" style={{ margin: 0, fontSize: 22, fontWeight: 700, letterSpacing: '-0.02em' }}>
            <Trans
              i18nKey="transfer.headline"
              values={{
                total: totalCount,
                progress: inProgressCount > 0 ? t('transfer.headlineProgressSuffix') : '',
                done: t('transfer.headlineDone', { n: doneCount }),
              }}
              components={{ done: <span style={{ color: 'var(--online)' }} /> }}
            />
          </h1>

          <div className="flex items-center gap-2 flex-wrap">
            {uploadBps > 0 && <Chip tone="lime" mono>↑ {formatBps(uploadBps)}</Chip>}
            {downloadBps > 0 && <Chip tone="sky" mono>↓ {formatBps(downloadBps)}</Chip>}
            {sessionTotalBytes > 0 && <Chip tone="outline" mono>{formatBytes(sessionTotalBytes)}</Chip>}
          </div>
        </header>

        <SpeedChart upBars={chartUp} downBars={chartDown} />

        <div className="flex items-center gap-2 flex-wrap">
          {FILTERS.map((f) => {
            const active = filter === f
            return (
              <button
                key={f}
                type="button"
                onClick={() => setFilter(f)}
                className={active ? 'droplet-primary' : 'droplet-pill'}
                style={{
                  padding: '6px 14px',
                  borderRadius: 9999,
                  fontSize: 12,
                  fontWeight: 600,
                  color: active ? '#ffffff' : 'var(--text-mute)',
                }}
              >
                {t(`transfer.filter.${f}`)}
              </button>
            )
          })}
        </div>

        <div style={{ display: 'flex', flexDirection: 'column', gap: 10 }}>
          {rows.length === 0 ? (
            <div style={{ padding: '32px 16px', textAlign: 'center', color: 'var(--text-faint)', fontSize: 13 }}>
              {t('history.empty')}
            </div>
          ) : (
            rows.map((r) => (
              <TransferRow
                key={r.id}
                row={r}
                onCancel={() => { void cancelTransfer(r.id) }}
                onRetry={r.from === '我' ? () => { void retryTransfer(r.id) } : undefined}
              />
            ))
          )}
        </div>
      </div>

      {!embedded && (
        <StatusBar peerCount={peerCount} hostIp={me.hostIp} connected={mode === 'live' ? conn === 'open' : true} />
      )}
    </div>
  )
}

function formatBps(bps: number): string {
  if (!bps || bps <= 1) return '0 B/s'
  if (bps < 1024) return `${Math.round(bps)} B/s`
  if (bps < 1024 * 1024) return `${(bps / 1024).toFixed(1)} KB/s`
  return `${(bps / 1024 / 1024).toFixed(1)} MB/s`
}
