import { useState } from 'react'
import { useTranslation } from 'react-i18next'
import { Chip } from '../components/Chip'
import { MeshDropLockup } from '../components/MeshDropLogo'
import { useEngine } from '../hooks/useEngine'
import { useTheme, type ThemeMode } from '../hooks/useTheme'
import { getGatewayEndpoint, isGatewayConfigured, setGatewayEndpoint } from '../lib/engine'

export function PairingPage({ onSend }: { onSend?: () => void }) {
  const { t, i18n } = useTranslation()
  const { mode: themeMode, setMode: setThemeMode } = useTheme()
  const me = useEngine((s) => s.me)
  const mode = useEngine((s) => s.mode)
  const conn = useEngine((s) => s.conn)
  const pair = useEngine((s) => s.pair)
  const forgetSession = useEngine((s) => s.forgetSession)

  const connected = mode === 'mock' || conn === 'open'
  const [code, setCode] = useState('')
  const [pairing, setPairing] = useState(false)
  const [pairErr, setPairErr] = useState<string | undefined>()

  const [gateway, setGateway] = useState(() => getGatewayEndpoint())
  const [gatewayErr, setGatewayErr] = useState<string | undefined>()
  const [gatewayReady, setGatewayReady] = useState(() => isGatewayConfigured())
  const [editingGateway, setEditingGateway] = useState(() => !isGatewayConfigured())

  const ensureGatewaySaved = (): boolean => {
    setGatewayErr(undefined)
    if (gatewayReady && !editingGateway) return true
    try {
      setGatewayEndpoint(gateway)
      const ok = isGatewayConfigured()
      setGatewayReady(ok)
      if (ok) setEditingGateway(false)
      return ok
    } catch (e) {
      setGatewayErr((e as Error).message)
      return false
    }
  }

  const submitCode = async () => {
    setPairErr(undefined)
    if (mode === 'live' && !ensureGatewaySaved()) {
      setPairErr(t('pairing.gateway.needGateway'))
      return
    }
    if (!code.trim()) return
    setPairing(true)
    try {
      const ok = await pair(code.trim())
      if (!ok) {
        setPairErr(t('pairing.code.invalid'))
      } else {
        setCode('')
        onSend?.()
      }
    } catch (e) {
      setPairErr((e as Error).message)
    } finally {
      setPairing(false)
    }
  }

  return (
    <div
      className="glacier-canvas"
      style={{
        minHeight: '100%',
        display: 'flex',
        flexDirection: 'column',
        padding: '20px 24px',
      }}
    >
      {/* Minimal top header */}
      <header className="flex items-center justify-between gap-3">
        <MeshDropLockup size={26} />
        <div className="flex items-center gap-2">
          <div className="droplet-pill flex items-center" style={{ padding: 3, gap: 2 }}>
            {(['zh-CN', 'en'] as const).map((lng) => {
              const active = i18n.language === lng
              return (
                <button
                  key={lng}
                  type="button"
                  onClick={() => { void i18n.changeLanguage(lng) }}
                  style={{
                    padding: '4px 9px',
                    borderRadius: 9999,
                    fontSize: 11,
                    fontWeight: 600,
                    background: active ? 'var(--accent)' : 'transparent',
                    color: active ? '#ffffff' : 'var(--text-mute)',
                  }}
                >
                  {lng === 'zh-CN' ? '中' : 'EN'}
                </button>
              )
            })}
          </div>
          <div className="droplet-pill flex items-center" style={{ padding: 3, gap: 2 }}>
            {(['system', 'light', 'dark'] as ThemeMode[]).map((m) => {
              const active = themeMode === m
              return (
                <button
                  key={m}
                  type="button"
                  onClick={() => setThemeMode(m)}
                  style={{
                    padding: '4px 9px',
                    borderRadius: 9999,
                    fontSize: 11,
                    fontWeight: 600,
                    background: active ? 'var(--accent)' : 'transparent',
                    color: active ? '#ffffff' : 'var(--text-mute)',
                  }}
                >
                  {t(`app.theme.${m}`)}
                </button>
              )
            })}
          </div>
        </div>
      </header>

      {/* Centered Single-Card Connect Surface */}
      <div style={{ flex: 1, display: 'flex', alignItems: 'center', justifyContent: 'center', padding: '24px 0' }}>
        <section
          className="water-droplet"
          style={{
            width: 'min(440px, 100%)',
            borderRadius: 26,
            padding: '30px 28px',
            display: 'flex',
            flexDirection: 'column',
            gap: 20,
          }}
        >
          <div>
            <div className="flex items-center justify-between gap-2" style={{ marginBottom: 8 }}>
              <Chip tone={connected ? 'emerald' : 'lime'}>
                ● {connected ? t('pairing.gateway.online') : conn === 'connecting' ? t('pairing.gateway.connecting') : t('pairing.eyebrow')}
              </Chip>
              {mode === 'live' && gatewayReady && !editingGateway && (
                <button
                  type="button"
                  onClick={() => setEditingGateway(true)}
                  style={{
                    fontSize: 11.5,
                    color: 'var(--text-mute)',
                    fontFamily: '"Geist Mono", monospace',
                  }}
                >
                  {getGatewayEndpoint()} · {t('pairing.gateway.edit')}
                </button>
              )}
            </div>

            <h1
              className="font-display"
              style={{
                margin: 0,
                fontSize: 26,
                fontWeight: 700,
                letterSpacing: '-0.025em',
                lineHeight: 1.15,
              }}
            >
              {connected ? `${t('pairing.connectedTitle')} ${me.name}` : t('pairing.titleLine1')}
            </h1>

            {!connected && (
              <p style={{ margin: '6px 0 0', fontSize: 13, color: 'var(--text-mute)', lineHeight: 1.5 }}>
                {t('pairing.intro')}
              </p>
            )}
          </div>

          {/* Gateway Endpoint Input (shown when unconfigured or editing) */}
          {mode === 'live' && (!gatewayReady || editingGateway) && (
            <div style={{ display: 'flex', flexDirection: 'column', gap: 6 }}>
              <div className="flex items-center gap-2">
                <input
                  value={gateway}
                  onChange={(e) => {
                    setGateway(e.target.value)
                    setGatewayErr(undefined)
                  }}
                  onKeyDown={(e) => {
                    if (e.key === 'Enter') {
                      e.preventDefault()
                      if (code.trim()) void submitCode()
                      else ensureGatewaySaved()
                    }
                  }}
                  placeholder={t('pairing.gateway.placeholder')}
                  spellCheck={false}
                  aria-label={t('pairing.gateway.label')}
                  style={{
                    flex: 1,
                    minWidth: 0,
                    padding: '10px 14px',
                    borderRadius: 14,
                    background: 'var(--surface)',
                    border: `1px solid ${gatewayErr ? 'var(--error)' : 'var(--border)'}`,
                    color: 'var(--text)',
                    fontFamily: '"Geist Mono", monospace',
                    fontSize: 12.5,
                  }}
                />
                <button
                  type="button"
                  onClick={ensureGatewaySaved}
                  className="droplet-pill"
                  style={{ padding: '10px 14px', fontSize: 12.5, fontWeight: 600, color: 'var(--accent)' }}
                >
                  {t('pairing.gateway.save')}
                </button>
              </div>
              {gatewayErr && (
                <div role="alert" style={{ fontSize: 12, color: 'var(--error)' }}>
                  {gatewayErr}
                </div>
              )}
            </div>
          )}

          {/* 6-char Pairing Code Input */}
          {!connected && (
            <form
              onSubmit={(e) => {
                e.preventDefault()
                void submitCode()
              }}
              style={{ display: 'flex', flexDirection: 'column', gap: 12 }}
            >
              <input
                value={code}
                onChange={(e) => {
                  setCode(e.target.value.toUpperCase().replace(/[^A-Z0-9·\s-]/g, ''))
                  setPairErr(undefined)
                }}
                placeholder={t('pairing.code.placeholder')}
                spellCheck={false}
                autoComplete="one-time-code"
                autoFocus
                aria-label={t('pairing.code.label')}
                style={{
                  width: '100%',
                  padding: '14px 16px',
                  borderRadius: 16,
                  background: 'var(--surface)',
                  border: `1px solid ${pairErr ? 'var(--error)' : 'var(--border)'}`,
                  color: 'var(--text)',
                  fontFamily: '"Geist Mono", monospace',
                  fontSize: 20,
                  fontWeight: 700,
                  letterSpacing: '0.24em',
                  textAlign: 'center',
                  textTransform: 'uppercase',
                }}
              />

              {pairErr && (
                <div role="alert" style={{ fontSize: 12.5, color: 'var(--error)', textAlign: 'center' }}>
                  {pairErr}
                </div>
              )}

              <button
                type="submit"
                disabled={pairing || !code.trim()}
                className="droplet-primary"
                style={{
                  width: '100%',
                  padding: '12px 18px',
                  borderRadius: 9999,
                  fontSize: 14,
                  fontWeight: 700,
                  opacity: pairing || !code.trim() ? 0.5 : 1,
                  cursor: pairing || !code.trim() ? 'default' : 'pointer',
                }}
              >
                {pairing ? t('pairing.code.pairing') : t('pairing.code.submit')}
              </button>
            </form>
          )}

          {/* Connected State Actions */}
          {connected && (
            <div style={{ display: 'flex', flexDirection: 'column', gap: 14 }}>
              {me.fingerprint && me.fingerprint !== '—' && (
                <details style={{ fontSize: 12, color: 'var(--text-mute)' }}>
                  <summary style={{ cursor: 'pointer', fontWeight: 600 }}>
                    {t('pairing.fingerprint')}
                  </summary>
                  <div
                    style={{
                      marginTop: 8,
                      padding: '10px 12px',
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

              <div className="flex items-center gap-2.5">
                {mode === 'live' && (
                  <button
                    type="button"
                    onClick={() => forgetSession()}
                    className="droplet-pill"
                    style={{
                      flex: 1,
                      padding: '11px 14px',
                      fontSize: 13,
                      fontWeight: 600,
                      color: 'var(--text-mute)',
                    }}
                  >
                    {t('pairing.gateway.unpair')}
                  </button>
                )}
                {onSend && (
                  <button
                    type="button"
                    onClick={onSend}
                    className="droplet-primary"
                    style={{
                      flex: 1.5,
                      padding: '11px 18px',
                      borderRadius: 9999,
                      fontSize: 13.5,
                      fontWeight: 700,
                    }}
                  >
                    {t('pairing.startSending')}
                  </button>
                )}
              </div>
            </div>
          )}
        </section>
      </div>
    </div>
  )
}
