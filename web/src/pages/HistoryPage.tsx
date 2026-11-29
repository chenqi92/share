import { useTranslation } from 'react-i18next'
import { Chip } from '../components/Chip'
import { MediaDocumentPreview } from '../components/MediaDocumentPreview'
import { StatusBar } from '../components/StatusBar'
import { MESHDROP_HISTORY_BY_DAY } from '../lib/mockData'
import { useEngine } from '../hooks/useEngine'

export function HistoryPage({ embedded = false }: { embedded?: boolean }) {
  const { t } = useTranslation()
  const devices = useEngine((s) => s.devices)
  const me = useEngine((s) => s.me)
  const liveHistory = useEngine((s) => s.history)
  const transfers = useEngine((s) => s.transfers)
  const mode = useEngine((s) => s.mode)
  const conn = useEngine((s) => s.conn)
  const cancelTransfer = useEngine((s) => s.cancelTransfer)
  const retryTransfer = useEngine((s) => s.retryTransfer)
  const deleteHistoryItem = useEngine((s) => s.deleteHistoryItem)
  const clearHistory = useEngine((s) => s.clearHistory)

  const peerCount = devices.filter((d) => d.online).length
  const history = liveHistory.length || mode === 'live' ? liveHistory : MESHDROP_HISTORY_BY_DAY

  const allItems = history.flatMap((d) => d.items)
  const total = allItems.length
  const incoming = allItems.filter((i) => i.dir === 'incoming').length
  const outgoing = allItems.filter((i) => i.dir === 'outgoing').length
  const failed = allItems.filter((i) => i.status === 'failed').length

  return (
    <div style={{ height: '100%', display: 'flex', flexDirection: 'column', minHeight: 0 }}>
      <div
        className="scroll-thin"
        style={{
          flex: 1,
          overflowY: 'auto',
          padding: embedded ? '20px 24px 24px' : '24px 28px',
          display: 'flex',
          flexDirection: 'column',
          gap: 20,
        }}
      >
        <header className="flex items-center justify-between flex-wrap gap-3">
          <h1 className="font-display" style={{ margin: 0, fontSize: 22, fontWeight: 700, letterSpacing: '-0.02em' }}>
            {t('history.headline', { total })}
          </h1>
          <div className="flex items-center gap-2 flex-wrap">
            <Chip tone="outline" mono>{t('history.recvSendCount', { recv: incoming, send: outgoing })}</Chip>
            {failed > 0 && <Chip tone="outline" mono>{t('history.failedCount', { n: failed })}</Chip>}
            {total > 0 && (
              <button
                type="button"
                onClick={() => { void clearHistory('all') }}
                className="droplet-pill"
                style={{ padding: '4px 11px', fontSize: 11.5, fontWeight: 600, color: 'var(--text-mute)' }}
              >
                {t('history.clearAll')}
              </button>
            )}
          </div>
        </header>

        {history.length === 0 && (
          <div style={{ padding: '44px 20px', textAlign: 'center', color: 'var(--text-faint)', fontSize: 13 }}>
            {t('history.empty')}
          </div>
        )}

        {history.map((day, di) => {
          const dayLabel = day.dayKey
            ? t(`history.day.${day.dayKey}`, { n: day.count ?? day.items.length })
            : (day.label ?? '')
          return (
            <section key={day.dayKey ?? day.label ?? di} style={{ display: 'flex', flexDirection: 'column', gap: 12 }}>
              <div style={{ fontSize: 12, fontWeight: 600, color: 'var(--text-mute)' }}>{dayLabel}</div>
              <div
                style={{
                  display: 'grid',
                  gridTemplateColumns: 'repeat(auto-fill, minmax(290px, 1fr))',
                  gap: 14,
                  alignItems: 'start',
                }}
              >
                {day.items.map((item) => {
                  const tr = transfers.find((r) => r.id === item.id)
                  return (
                    <div key={item.id} style={{ display: 'flex', flexDirection: 'column', gap: 6 }}>
                      <div className="flex items-center justify-between" style={{ fontSize: 11.5, color: 'var(--text-faint)', padding: '0 4px' }}>
                        <span style={{ fontWeight: 600, color: item.dir === 'incoming' ? 'var(--sky)' : 'var(--accent)' }}>
                          {item.dir === 'incoming' ? t('history.fromPeer', { peer: item.peer }) : t('history.toPeer', { peer: item.peer })}
                        </span>
                        <span style={{ fontFamily: '"Geist Mono", monospace', fontSize: 10.5 }}>{item.time}</span>
                      </div>
                      <MediaDocumentPreview
                        entry={item}
                        mode={mode}
                        transfer={tr}
                        compact
                        onCancel={() => { void cancelTransfer(item.id) }}
                        onRetry={item.dir === 'outgoing' ? () => { void retryTransfer(item.id) } : undefined}
                        onDelete={() => { void deleteHistoryItem(item.id) }}
                      />
                    </div>
                  )
                })}
              </div>
            </section>
          )
        })}
      </div>

      {!embedded && (
        <StatusBar peerCount={peerCount} hostIp={me.hostIp} connected={mode === 'live' ? conn === 'open' : true} />
      )}
    </div>
  )
}
