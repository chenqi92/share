import { useTranslation } from 'react-i18next'
import { useEngine } from '../hooks/useEngine'
import { Avatar } from './Avatar'
import { FileCard } from './FileCard'

export function IncomingPrompts() {
  const { t } = useTranslation()
  const devices = useEngine((s) => s.devices)
  const pendingPairing = useEngine((s) => s.pendingPairing)
  const pendingOffer = useEngine((s) => s.pendingOffer)
  const acceptPairing = useEngine((s) => s.acceptPairing)
  const rejectPairing = useEngine((s) => s.rejectPairing)
  const acceptOffer = useEngine((s) => s.acceptOffer)
  const rejectOffer = useEngine((s) => s.rejectOffer)

  if (!pendingPairing && !pendingOffer) return null

  const offerPeer = pendingOffer
    ? devices.find((d) => d.id === pendingOffer.peerId || d.who === pendingOffer.peer)
    : undefined

  return (
    <aside
      aria-live="polite"
      style={{
        position: 'fixed',
        right: 20,
        bottom: 20,
        zIndex: 45,
        width: 'min(370px, calc(100vw - 32px))',
        display: 'flex',
        flexDirection: 'column',
        gap: 12,
      }}
    >
      {pendingPairing && (
        <div
          className="water-droplet"
          style={{
            borderRadius: 24,
            padding: '18px 20px',
            display: 'flex',
            flexDirection: 'column',
            gap: 12,
          }}
        >
          <div className="flex items-center justify-between gap-2">
            <span className="font-display" style={{ fontSize: 15, fontWeight: 700, color: 'var(--text)' }}>
              {t('pairing.pending.title', { who: pendingPairing.peer })}
            </span>
            <span style={{ fontSize: 11, color: 'var(--text-faint)', fontFamily: '"Geist Mono", monospace' }}>
              {pendingPairing.receivedAt}
            </span>
          </div>

          {pendingPairing.fingerprint && (
            <div
              style={{
                padding: '8px 10px',
                borderRadius: 12,
                background: 'var(--ink-06)',
                border: '1px solid var(--border)',
                fontFamily: '"Geist Mono", monospace',
                fontSize: 11,
                color: 'var(--text-mute)',
                wordBreak: 'break-all',
              }}
            >
              {pendingPairing.fingerprint}
            </div>
          )}

          <div className="flex items-center gap-2.5">
            <button
              type="button"
              onClick={() => { void rejectPairing() }}
              className="droplet-pill"
              style={{
                flex: 1,
                padding: '9px 14px',
                fontSize: 13,
                fontWeight: 600,
                color: 'var(--text-mute)',
              }}
            >
              {t('pairing.pending.reject')}
            </button>
            <button
              type="button"
              onClick={() => { void acceptPairing(true) }}
              className="droplet-primary"
              style={{
                flex: 1.4,
                padding: '9px 14px',
                borderRadius: 9999,
                fontSize: 13,
                fontWeight: 600,
              }}
            >
              {t('pairing.pending.trust')}
            </button>
          </div>
        </div>
      )}

      {pendingOffer && (
        <div
          className="water-droplet"
          style={{
            borderRadius: 24,
            padding: '18px 20px',
            display: 'flex',
            flexDirection: 'column',
            gap: 12,
          }}
        >
          <div className="flex items-center gap-2.5">
            <Avatar
              initials={offerPeer?.initials ?? pendingOffer.peer.slice(0, 2).toUpperCase()}
              color={offerPeer?.color ?? '#7DD3FC'}
              size={34}
              ring="lime"
            />
            <div className="min-w-0 flex-1">
              <div className="font-display truncate" style={{ fontSize: 14.5, fontWeight: 700 }}>
                {t('receive.incomingWantsToSend', { who: pendingOffer.peer })}
              </div>
              <div className="truncate" style={{ fontSize: 11.5, color: 'var(--text-faint)' }}>
                {pendingOffer.deviceName}
              </div>
            </div>
          </div>

          <div
            style={{
              padding: '10px 12px',
              borderRadius: 15,
              background: 'var(--surface)',
              border: '1px solid var(--border)',
            }}
          >
            <FileCard
              ext={pendingOffer.ext || 'file'}
              name={pendingOffer.fileName}
              size={pendingOffer.fileSize}
              width={36}
              height={40}
            />
          </div>

          {pendingOffer.note && (
            <div
              style={{
                padding: '8px 12px',
                borderRadius: 12,
                background: 'var(--lime-fill)',
                fontSize: 12.5,
                color: 'var(--text)',
              }}
            >
              {pendingOffer.note}
            </div>
          )}

          <div className="flex items-center gap-2.5">
            <button
              type="button"
              onClick={() => { void rejectOffer() }}
              className="droplet-pill"
              style={{
                flex: 1,
                padding: '9px 14px',
                fontSize: 13,
                fontWeight: 600,
                color: 'var(--text-mute)',
              }}
            >
              {t('common.reject')}
            </button>
            <button
              type="button"
              onClick={() => { void acceptOffer() }}
              className="droplet-primary"
              style={{
                flex: 1.4,
                padding: '9px 14px',
                borderRadius: 9999,
                fontSize: 13,
                fontWeight: 600,
              }}
            >
              {t('common.accept')}
            </button>
          </div>
        </div>
      )}
    </aside>
  )
}
