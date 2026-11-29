import { useTranslation } from 'react-i18next'

interface Props {
  peerCount: number
  connected?: boolean
  guestMode?: boolean
  hostIp?: string
  modeLabel?: string
}

export function StatusBar({ peerCount, connected = false, hostIp = '' }: Props) {
  const { t } = useTranslation()
  return (
    <div
      style={{
        height: 32,
        display: 'flex',
        alignItems: 'center',
        gap: 10,
        padding: '0 18px',
        borderTop: '1px solid var(--border)',
        color: 'var(--text-faint)',
        fontSize: 11.5,
        flexShrink: 0,
      }}
    >
      <span style={{ display: 'inline-flex', alignItems: 'center', gap: 6, color: 'var(--text-mute)', fontWeight: 500 }}>
        <span
          aria-hidden
          style={{
            width: 7,
            height: 7,
            borderRadius: '50%',
            background: connected ? 'var(--online)' : 'var(--error)',
            boxShadow: connected ? '0 0 0 3px var(--emerald-fill)' : 'none',
          }}
        />
        {connected ? t('statusBar.connected') : t('statusBar.offline')}
      </span>
      <span style={{ opacity: 0.4 }}>·</span>
      <span>{t('statusBar.peers', { n: peerCount })}</span>
      {hostIp && hostIp !== '—' && (
        <>
          <span style={{ opacity: 0.4 }}>·</span>
          <span style={{ fontFamily: '"Geist Mono", monospace', fontSize: 11 }}>{hostIp}</span>
        </>
      )}
    </div>
  )
}
