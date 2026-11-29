import { useTranslation } from 'react-i18next'
import { useEngine } from '../hooks/useEngine'
import { MESHDROP_PENDING_OFFER } from '../lib/mockData'
import { Avatar } from '../components/Avatar'
import { FileCard } from '../components/FileCard'
import { KindGlyph } from '../components/KindGlyph'
import { StatusBar } from '../components/StatusBar'

export function ReceivePage({ embedded = false }: { embedded?: boolean }) {
  const { t } = useTranslation()
  const devices = useEngine((s) => s.devices)
  const me = useEngine((s) => s.me)
  const mode = useEngine((s) => s.mode)
  const conn = useEngine((s) => s.conn)
  const live = useEngine((s) => s.pendingOffer)
  const acceptOffer = useEngine((s) => s.acceptOffer)
  const rejectOffer = useEngine((s) => s.rejectOffer)

  const offer = live ?? (mode === 'mock' ? MESHDROP_PENDING_OFFER : undefined)
  const peer = offer
    ? devices.find((d) => d.id === offer.peerId || d.who === offer.peer) ?? {
        initials: offer.peer.slice(0, 2).toUpperCase(),
        color: '#7DD3FC',
        kind: 'mac' as const,
        os: t('receive.unknownPeer'),
        rtt: 0,
      }
    : undefined
  const peerCount = devices.filter((d) => d.online).length

  if (!offer || !peer) {
    return (
      <div style={{ height: '100%', display: 'flex', flexDirection: 'column' }}>
        <div
          style={{
            flex: 1,
            display: 'flex',
            alignItems: 'center',
            justifyContent: 'center',
            color: 'var(--text-faint)',
            fontSize: 13.5,
          }}
        >
          {t('receive.noPendingOffer')}
        </div>
        {!embedded && (
          <StatusBar peerCount={peerCount} hostIp={me.hostIp} connected={mode === 'live' ? conn === 'open' : true} />
        )}
      </div>
    )
  }

  return (
    <div style={{ height: '100%', display: 'flex', flexDirection: 'column' }}>
      <div
        style={{
          flex: 1,
          display: 'flex',
          alignItems: 'center',
          justifyContent: 'center',
          padding: '28px 20px',
        }}
      >
        <div
          className="water-droplet"
          style={{
            width: 'min(480px, 100%)',
            borderRadius: 26,
            padding: '26px 28px',
            display: 'flex',
            flexDirection: 'column',
            gap: 18,
          }}
        >
          <div className="flex items-center gap-3">
            <Avatar initials={peer.initials} color={peer.color} size={46} ring="lime" />
            <div className="min-w-0 flex-1">
              <div className="font-display truncate" style={{ fontSize: 18, fontWeight: 700, letterSpacing: '-0.015em' }}>
                {t('receive.incomingWantsToSend', { who: offer.peer })}
              </div>
              <div
                className="flex items-center gap-1.5"
                style={{ marginTop: 3, color: 'var(--text-faint)', fontSize: 12 }}
              >
                <KindGlyph kind={peer.kind} size={10} />
                <span>{peer.os}</span>
                {peer.rtt > 0 && (
                  <>
                    <span>·</span>
                    <span style={{ fontFamily: '"Geist Mono", monospace' }}>{peer.rtt} ms</span>
                  </>
                )}
              </div>
            </div>
            <span style={{ fontFamily: '"Geist Mono", monospace', fontSize: 11, color: 'var(--text-faint)' }}>
              {offer.receivedAt}
            </span>
          </div>

          <div
            style={{
              padding: '14px 16px',
              background: 'var(--surface)',
              border: '1px solid var(--border)',
              borderRadius: 18,
            }}
          >
            <FileCard
              ext={offer.ext ?? 'file'}
              name={offer.fileName}
              size={offer.fileSize}
              meta={offer.pages ? t('receive.fileMeta', { pages: offer.pages }) : undefined}
            />
          </div>

          {offer.note && (
            <div
              style={{
                padding: '10px 14px',
                borderRadius: 14,
                background: 'var(--lime-fill)',
                fontSize: 13,
                color: 'var(--text)',
                lineHeight: 1.5,
              }}
            >
              {offer.note}
            </div>
          )}

          <div className="flex gap-3" style={{ marginTop: 4 }}>
            <button
              type="button"
              onClick={() => { void rejectOffer() }}
              className="droplet-pill"
              style={{
                flex: 1,
                padding: '11px 18px',
                color: 'var(--text-mute)',
                fontWeight: 600,
                fontSize: 13.5,
              }}
            >
              {t('receive.reject')}
            </button>
            <button
              type="button"
              onClick={() => { void acceptOffer() }}
              className="droplet-primary"
              style={{
                flex: 1.4,
                padding: '11px 18px',
                borderRadius: 9999,
                fontWeight: 700,
                fontSize: 13.5,
              }}
            >
              {t('receive.acceptAndOpen')}
            </button>
          </div>
        </div>
      </div>

      {!embedded && (
        <StatusBar peerCount={peerCount} hostIp={me.hostIp} connected={mode === 'live' ? conn === 'open' : true} />
      )}
    </div>
  )
}
