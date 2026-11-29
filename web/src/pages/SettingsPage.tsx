import { useState } from 'react'
import { useTranslation } from 'react-i18next'
import { Chip } from '../components/Chip'
import { StatusBar } from '../components/StatusBar'
import { useEngine } from '../hooks/useEngine'
import { useTheme, type ThemeMode } from '../hooks/useTheme'
import { getGatewayEndpoint } from '../lib/engine'
import { loadSettings, saveSettings, type AppSettings } from '../lib/settings'

interface ToggleRowProps {
  label: string
  value: boolean
  onChange: (v: boolean) => void
}

function ToggleRow({ label, value, onChange }: ToggleRowProps) {
  return (
    <div
      className="water-droplet"
      style={{
        padding: '13px 16px',
        borderRadius: 18,
        display: 'flex',
        alignItems: 'center',
        justifyContent: 'space-between',
        gap: 14,
      }}
    >
      <span className="font-display" style={{ fontSize: 13.5, fontWeight: 600 }}>
        {label}
      </span>
      <button
        type="button"
        onClick={() => onChange(!value)}
        aria-pressed={value}
        aria-label={label}
        style={{
          width: 44,
          height: 25,
          borderRadius: 9999,
          background: value ? 'var(--accent)' : 'var(--ink-12)',
          border: '1px solid var(--border)',
          padding: 2,
          position: 'relative',
          flexShrink: 0,
        }}
      >
        <span
          style={{
            position: 'absolute',
            top: 2,
            left: value ? 21 : 2,
            width: 19,
            height: 19,
            borderRadius: '50%',
            background: '#ffffff',
            boxShadow: '0 2px 5px rgba(0,0,0,0.2)',
            transition: 'left 180ms ease-out',
          }}
        />
      </button>
    </div>
  )
}

interface SelectOption {
  value: string
  label: string
}

function PillGroupRow({
  label,
  value,
  options,
  onChange,
}: {
  label: string
  value: string
  options: SelectOption[]
  onChange: (v: string) => void
}) {
  return (
    <div
      className="water-droplet"
      style={{
        padding: '13px 16px',
        borderRadius: 18,
        display: 'flex',
        alignItems: 'center',
        justifyContent: 'space-between',
        flexWrap: 'wrap',
        gap: 10,
      }}
    >
      <span className="font-display" style={{ fontSize: 13.5, fontWeight: 600 }}>
        {label}
      </span>
      <div className="flex flex-wrap gap-1.5">
        {options.map((o) => {
          const active = value === o.value
          return (
            <button
              key={o.value}
              type="button"
              onClick={() => onChange(o.value)}
              className={active ? 'droplet-primary' : 'droplet-pill'}
              style={{
                padding: '5px 12px',
                borderRadius: 9999,
                fontSize: 12,
                fontWeight: 600,
                color: active ? '#ffffff' : 'var(--text-mute)',
              }}
            >
              {o.label}
            </button>
          )
        })}
      </div>
    </div>
  )
}

export function SettingsPage({ embedded = false }: { embedded?: boolean }) {
  const { t, i18n } = useTranslation()
  const { mode: themeMode, setMode: setThemeMode } = useTheme()
  const [settings, setSettings] = useState<AppSettings>(() => loadSettings())
  const updateSettings = (patch: Partial<AppSettings>) =>
    setSettings((prev) => {
      const next = { ...prev, ...patch }
      saveSettings(next)
      return next
    })

  const devices = useEngine((s) => s.devices)
  const me = useEngine((s) => s.me)
  const mode = useEngine((s) => s.mode)
  const conn = useEngine((s) => s.conn)
  const vpnStatus = useEngine((s) => s.vpnStatus)
  const addVpnPeer = useEngine((s) => s.addVpnPeer)
  const removeVpnPeer = useEngine((s) => s.removeVpnPeer)
  const forgetSession = useEngine((s) => s.forgetSession)
  const peerCount = devices.filter((d) => d.online).length

  const [vpnInput, setVpnInput] = useState('')
  const [vpnError, setVpnError] = useState<string | undefined>()
  const [vpnBusy, setVpnBusy] = useState(false)

  const handleAddVpn = async () => {
    if (!vpnInput.trim() || vpnBusy) return
    setVpnError(undefined)
    setVpnBusy(true)
    try {
      await addVpnPeer(vpnInput)
      setVpnInput('')
    } catch (e) {
      setVpnError((e as Error).message)
    } finally {
      setVpnBusy(false)
    }
  }

  const connLabel = (() => {
    switch (conn) {
      case 'open': return t('settings.session.conn.open')
      case 'connecting': return t('settings.session.conn.connecting')
      case 'closed': return t('settings.session.conn.closed')
      case 'unpaired': return t('settings.session.conn.unpaired')
      case 'idle': return t('settings.session.conn.idle')
    }
  })()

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
          gap: 18,
          maxWidth: 780,
          width: '100%',
        }}
      >
        <h1 className="font-display" style={{ margin: 0, fontSize: 22, fontWeight: 700, letterSpacing: '-0.02em' }}>
          {t('settings.titleLead')}
        </h1>

        {/* Appearance & Language */}
        <section style={{ display: 'flex', flexDirection: 'column', gap: 10 }}>
          <div style={{ fontSize: 12, fontWeight: 600, color: 'var(--text-mute)' }}>
            {t('settings.appearance.section')}
          </div>
          <PillGroupRow
            label={t('settings.appearance.theme')}
            value={themeMode}
            options={[
              { value: 'system', label: t('app.theme.system') },
              { value: 'light', label: t('app.theme.light') },
              { value: 'dark', label: t('app.theme.dark') },
            ]}
            onChange={(v) => setThemeMode(v as ThemeMode)}
          />
          <PillGroupRow
            label={t('settings.appearance.language')}
            value={i18n.language === 'en' ? 'en' : 'zh-CN'}
            options={[
              { value: 'zh-CN', label: '简体中文' },
              { value: 'en', label: 'English' },
            ]}
            onChange={(v) => { void i18n.changeLanguage(v) }}
          />
        </section>

        {/* Network & VPN / Direct IP */}
        <section style={{ display: 'flex', flexDirection: 'column', gap: 10 }}>
          <div style={{ fontSize: 12, fontWeight: 600, color: 'var(--text-mute)' }}>
            {t('vpn.section')}
          </div>
          <div
            className="water-droplet"
            style={{
              padding: '15px 18px',
              borderRadius: 20,
              display: 'flex',
              flexDirection: 'column',
              gap: 12,
            }}
          >
            <div className="flex items-center justify-between gap-2 flex-wrap">
              <div className="flex items-center gap-2">
                <Chip tone={vpnStatus.enabled ? 'sky' : 'outline'} mono>
                  ● {vpnStatus.enabled ? t('vpn.active') : t('vpn.standby')}
                </Chip>
                {vpnStatus.interfaceName && (
                  <span style={{ fontFamily: '"Geist Mono", monospace', fontSize: 11.5, color: 'var(--text-mute)' }}>
                    {vpnStatus.interfaceName}
                  </span>
                )}
              </div>
              {vpnStatus.ip && (
                <span style={{ fontFamily: '"Geist Mono", monospace', fontSize: 11.5, color: 'var(--text-faint)' }}>
                  {vpnStatus.ip}
                </span>
              )}
            </div>

            <form
              onSubmit={(e) => {
                e.preventDefault()
                void handleAddVpn()
              }}
              className="flex items-center gap-2"
            >
              <input
                value={vpnInput}
                onChange={(e) => {
                  setVpnInput(e.target.value)
                  setVpnError(undefined)
                }}
                placeholder={t('vpn.placeholder')}
                spellCheck={false}
                aria-label={t('vpn.addTitle')}
                style={{
                  flex: 1,
                  minWidth: 0,
                  padding: '8px 13px',
                  borderRadius: 14,
                  background: 'var(--surface)',
                  border: `1px solid ${vpnError ? 'var(--error)' : 'var(--border)'}`,
                  color: 'var(--text)',
                  fontFamily: '"Geist Mono", monospace',
                  fontSize: 12.5,
                }}
              />
              <button
                type="submit"
                disabled={!vpnInput.trim() || vpnBusy}
                className="droplet-primary"
                style={{
                  padding: '8px 16px',
                  borderRadius: 9999,
                  fontSize: 12.5,
                  fontWeight: 600,
                  opacity: !vpnInput.trim() || vpnBusy ? 0.45 : 1,
                }}
              >
                {t('vpn.connectBtn')}
              </button>
            </form>

            {vpnError && (
              <div role="alert" style={{ fontSize: 12, color: 'var(--error)' }}>
                {vpnError}
              </div>
            )}

            {vpnStatus.peers.length > 0 && (
              <div className="flex flex-wrap gap-2">
                {vpnStatus.peers.map((ep) => (
                  <span
                    key={ep}
                    className="droplet-pill"
                    style={{
                      padding: '4px 6px 4px 11px',
                      display: 'inline-flex',
                      alignItems: 'center',
                      gap: 6,
                      fontFamily: '"Geist Mono", monospace',
                      fontSize: 11.5,
                    }}
                  >
                    <span>{ep}</span>
                    <button
                      type="button"
                      onClick={() => { void removeVpnPeer(ep) }}
                      aria-label={`${t('common.delete')} ${ep}`}
                      style={{
                        width: 20,
                        height: 20,
                        borderRadius: '50%',
                        background: 'var(--ink-06)',
                        color: 'var(--text-mute)',
                        fontSize: 12,
                        display: 'inline-flex',
                        alignItems: 'center',
                        justifyContent: 'center',
                      }}
                    >
                      ×
                    </button>
                  </span>
                ))}
              </div>
            )}
          </div>
        </section>

        {/* Receive & Notifications */}
        <section style={{ display: 'flex', flexDirection: 'column', gap: 10 }}>
          <div style={{ fontSize: 12, fontWeight: 600, color: 'var(--text-mute)' }}>
            {t('settings.security.section')}
          </div>
          <ToggleRow
            label={t('settings.security.autoAccept')}
            value={settings.autoAccept}
            onChange={(v) => updateSettings({ autoAccept: v })}
          />
          <ToggleRow
            label={t('settings.security.notify')}
            value={settings.notifications}
            onChange={(v) => {
              updateSettings({ notifications: v })
              if (
                v &&
                typeof window !== 'undefined' &&
                'Notification' in window &&
                Notification.permission === 'default'
              ) {
                Notification.requestPermission().catch(() => { /* ignore */ })
              }
            }}
          />
        </section>

        {/* Gateway Session & Fingerprint */}
        <section style={{ display: 'flex', flexDirection: 'column', gap: 10 }}>
          <div style={{ fontSize: 12, fontWeight: 600, color: 'var(--text-mute)' }}>
            {t('settings.session.section')}
          </div>
          <div
            className="water-droplet"
            style={{
              padding: '15px 18px',
              borderRadius: 20,
              display: 'flex',
              flexDirection: 'column',
              gap: 12,
            }}
          >
            <div className="flex items-center justify-between gap-3 flex-wrap">
              <div className="flex items-center gap-2.5">
                <Chip tone={mode === 'mock' || conn === 'open' ? 'emerald' : 'outline'}>
                  ● {mode === 'mock' ? t('settings.about.modeMock') : connLabel}
                </Chip>
                <span style={{ fontFamily: '"Geist Mono", monospace', fontSize: 12, color: 'var(--text-mute)' }}>
                  {mode === 'live'
                    ? (getGatewayEndpoint() || window.location.origin)
                    : `${me.name} · ${me.hostIp}`}
                </span>
              </div>

              {mode === 'live' && (
                <button
                  type="button"
                  onClick={() => forgetSession()}
                  className="droplet-pill"
                  style={{
                    padding: '6px 14px',
                    fontSize: 12,
                    fontWeight: 600,
                    color: 'var(--error)',
                  }}
                >
                  {t('settings.session.reconnect')}
                </button>
              )}
            </div>

            {me.fingerprint && me.fingerprint !== '—' && (
              <details style={{ fontSize: 12, color: 'var(--text-mute)' }}>
                <summary style={{ cursor: 'pointer', fontWeight: 600 }}>
                  {t('settings.security.fingerprintLabel')}
                </summary>
                <div
                  style={{
                    marginTop: 8,
                    padding: '8px 10px',
                    borderRadius: 12,
                    background: 'var(--surface)',
                    border: '1px solid var(--border)',
                    fontFamily: '"Geist Mono", monospace',
                    fontSize: 11.5,
                    wordBreak: 'break-all',
                  }}
                >
                  {me.fingerprint}
                </div>
              </details>
            )}
          </div>
        </section>
      </div>

      {!embedded && (
        <StatusBar peerCount={peerCount} hostIp={me.hostIp} connected={mode === 'live' ? conn === 'open' : true} />
      )}
    </div>
  )
}
