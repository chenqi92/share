import { Trans, useTranslation } from 'react-i18next'
import { Chip } from './Chip'
import { MeshDropLockup } from './MeshDropLogo'

interface Props {
  peerCount: number
  hostIp?: string
}

export function HeroBand({ peerCount, hostIp }: Props) {
  const { t } = useTranslation()
  return (
    <section
      className="water-droplet"
      style={{
        padding: '24px 28px',
        borderRadius: 24,
        position: 'relative',
        overflow: 'hidden',
      }}
    >
      <div className="flex items-center justify-between gap-4 flex-wrap">
        <MeshDropLockup size={28} />
        <Chip tone="emerald">● {t('hero.onlineCount', { n: peerCount })}</Chip>
      </div>

      <h1
        className="font-display"
        style={{
          marginTop: 18,
          marginBottom: 0,
          fontSize: 'clamp(26px, 3.2vw, 36px)',
          lineHeight: 1.1,
          fontWeight: 700,
          letterSpacing: '-0.025em',
          color: 'var(--text)',
        }}
      >
        {t('hero.titleLine1')}
        <span style={{ color: 'var(--accent)' }}>{t('hero.titleLine2')}</span>
      </h1>

      <p style={{ marginTop: 8, marginBottom: 0, fontSize: 13.5, color: 'var(--text-mute)' }}>
        <Trans
          i18nKey="hero.body"
          values={{ host: hostIp && hostIp !== '—' ? hostIp : t('hero.hostUnknown') }}
          components={{
            mono: <span style={{ fontFamily: '"Geist Mono", monospace', color: 'var(--text)' }} />,
          }}
        />
      </p>
    </section>
  )
}
