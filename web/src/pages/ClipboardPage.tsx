import { useEffect, useState } from 'react'
import { useTranslation } from 'react-i18next'
import { Chip } from '../components/Chip'
import { CopyButton } from '../components/CopyButton'
import { StatusBar } from '../components/StatusBar'
import { type ClipboardItem } from '../lib/mockData'
import { useEngine } from '../hooks/useEngine'

const KIND_TONE: Record<ClipboardItem['kind'], 'sky' | 'flame' | 'outline'> = {
  link: 'sky',
  code: 'flame',
  text: 'outline',
}

function ClipboardCell({ item }: { item: ClipboardItem }) {
  const { t } = useTranslation()
  const isCode = item.kind === 'code'
  const isLink = item.kind === 'link' && /^https?:\/\//i.test(item.body.trim())

  return (
    <div
      className="water-droplet"
      style={{
        borderRadius: 20,
        padding: 16,
        display: 'flex',
        flexDirection: 'column',
        gap: 10,
      }}
    >
      <div className="flex items-center justify-between gap-2" style={{ fontSize: 12 }}>
        <span style={{ fontWeight: 600, color: item.who === '我' ? 'var(--accent)' : 'var(--text)' }}>
          {item.who === '我' ? t('clipboard.fromMe') : t('clipboard.fromPeer', { who: item.who })}
        </span>
        <span style={{ fontFamily: '"Geist Mono", monospace', fontSize: 11, color: 'var(--text-faint)' }}>
          {item.ago}
        </span>
      </div>

      <div
        className="scroll-thin"
        style={{
          padding: '11px 13px',
          borderRadius: 14,
          background: 'var(--surface)',
          border: '1px solid var(--border)',
          fontSize: 12.5,
          lineHeight: 1.55,
          color: 'var(--text)',
          fontFamily: isCode ? '"Geist Mono", monospace' : 'inherit',
          whiteSpace: 'pre-wrap',
          wordBreak: 'break-word',
          maxHeight: 160,
          overflowY: 'auto',
        }}
      >
        {isLink ? (
          <a
            href={item.body.trim()}
            target="_blank"
            rel="noopener noreferrer"
            style={{ color: 'var(--accent)', textDecoration: 'underline', textUnderlineOffset: 2 }}
          >
            {item.body}
          </a>
        ) : (
          item.body
        )}
      </div>

      <div className="flex items-center justify-between gap-2" style={{ marginTop: 'auto' }}>
        <Chip tone={KIND_TONE[item.kind]} mono>
          {item.kind.toUpperCase()}
          {item.lang ? ` · ${item.lang}` : ''}
        </Chip>
        <CopyButton text={item.body} compact label={t('clipboard.copy')} />
      </div>
    </div>
  )
}

export function ClipboardPage({ embedded = false }: { embedded?: boolean }) {
  const { t } = useTranslation()
  const devices = useEngine((s) => s.devices)
  const me = useEngine((s) => s.me)
  const inbox = useEngine((s) => s.clipboardInbox)
  const selectedPeerId = useEngine((s) => s.selectedPeerId)
  const pushClipboard = useEngine((s) => s.pushClipboard)
  const mode = useEngine((s) => s.mode)
  const conn = useEngine((s) => s.conn)
  const peerCount = devices.filter((d) => d.online).length

  const online = devices.filter((d) => d.online)
  const [target, setTarget] = useState<string>(selectedPeerId ?? online[0]?.id ?? '')
  const [draft, setDraft] = useState('')
  const [busy, setBusy] = useState(false)

  useEffect(() => {
    if (selectedPeerId && online.some((d) => d.id === selectedPeerId)) {
      setTarget(selectedPeerId)
    } else if (!target && online[0]?.id) {
      setTarget(online[0].id)
    }
  }, [selectedPeerId, online, target])

  const readSystemClipboard = async () => {
    try {
      const text = await navigator.clipboard?.readText()
      if (text) setDraft(text)
    } catch {
      /* User can paste manually if clipboard read permission is denied */
    }
  }

  const doPush = async () => {
    const content = draft.trim()
    if (!content || !target || busy) return
    setBusy(true)
    try {
      await pushClipboard(target, content)
      setDraft('')
    } finally {
      setBusy(false)
    }
  }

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
        }}
      >
        <header className="flex items-center justify-between flex-wrap gap-3">
          <h1 className="font-display" style={{ margin: 0, fontSize: 22, fontWeight: 700, letterSpacing: '-0.02em' }}>
            {t('clipboard.headline')}
          </h1>
          <Chip tone="outline" mono>{t('clipboard.itemCount', { n: inbox.length })}</Chip>
        </header>

        <section
          className="water-droplet"
          style={{
            borderRadius: 22,
            padding: 18,
            display: 'flex',
            flexDirection: 'column',
            gap: 12,
          }}
        >
          <div className="flex items-center gap-2.5 flex-wrap">
            <span style={{ fontSize: 12.5, fontWeight: 600, color: 'var(--text-mute)' }}>
              {t('clipboard.pushTo')}
            </span>
            <select
              value={target}
              onChange={(e) => setTarget(e.target.value)}
              className="droplet-pill"
              style={{
                padding: '6px 12px',
                color: 'var(--text)',
                fontSize: 12.5,
                fontWeight: 600,
              }}
            >
              {online.length === 0 && <option value="">{t('common.noOnlineDevices')}</option>}
              {online.map((d) => (
                <option key={d.id} value={d.id}>{d.who} · {d.name}</option>
              ))}
            </select>

            <button
              type="button"
              onClick={() => { void readSystemClipboard() }}
              className="droplet-pill"
              style={{
                marginLeft: 'auto',
                padding: '6px 12px',
                color: 'var(--text-mute)',
                fontSize: 12,
                fontWeight: 600,
              }}
            >
              {t('clipboard.readSystem')}
            </button>
          </div>

          <textarea
            value={draft}
            onChange={(e) => setDraft(e.target.value)}
            onKeyDown={(e) => {
              if ((e.metaKey || e.ctrlKey) && e.key === 'Enter') {
                e.preventDefault()
                void doPush()
              }
            }}
            placeholder={t('clipboard.composerPlaceholder')}
            rows={3}
            style={{
              width: '100%',
              resize: 'vertical',
              background: 'var(--surface)',
              border: '1px solid var(--border)',
              borderRadius: 16,
              padding: '11px 14px',
              color: 'var(--text)',
              fontSize: 13,
              lineHeight: 1.55,
            }}
          />

          <div className="flex items-center justify-end">
            <button
              type="button"
              onClick={() => { void doPush() }}
              disabled={!draft.trim() || !target || busy}
              className="droplet-primary"
              style={{
                borderRadius: 9999,
                padding: '8px 20px',
                fontSize: 12.5,
                fontWeight: 600,
                opacity: !draft.trim() || !target || busy ? 0.45 : 1,
                cursor: !draft.trim() || !target || busy ? 'default' : 'pointer',
              }}
            >
              {busy ? t('clipboard.pushing') : t('clipboard.push')}
            </button>
          </div>
        </section>

        <section style={{ display: 'flex', flexDirection: 'column', gap: 12 }}>
          {inbox.length === 0 ? (
            <div style={{ padding: '36px 20px', textAlign: 'center', color: 'var(--text-faint)', fontSize: 13 }}>
              {t('clipboard.empty')}
            </div>
          ) : (
            <div
              style={{
                display: 'grid',
                gridTemplateColumns: 'repeat(auto-fill, minmax(270px, 1fr))',
                gap: 12,
              }}
            >
              {inbox.map((item) => (
                <ClipboardCell key={item.id} item={item} />
              ))}
            </div>
          )}
        </section>
      </div>

      {!embedded && (
        <StatusBar peerCount={peerCount} hostIp={me.hostIp} connected={mode === 'live' ? conn === 'open' : true} />
      )}
    </div>
  )
}
