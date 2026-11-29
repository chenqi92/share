import { useRef, type CSSProperties, type ReactNode } from 'react'
import { useTranslation } from 'react-i18next'

let lastAnnounced = ''

function legacyCopy(text: string): boolean {
  const prevFocus = document.activeElement as HTMLElement | null
  const field = Object.assign(document.createElement('textarea'), { value: text })
  field.setAttribute('readonly', '')
  field.style.cssText = 'position:fixed;inset-block-start:0;opacity:0;pointer-events:none'
  document.body.append(field)
  field.select()
  try {
    return document.execCommand('copy')
  } finally {
    field.remove()
    prevFocus?.focus({ preventScroll: true })
  }
}

interface Props {
  text: string
  label?: string
  ariaLabel?: string
  compact?: boolean
  style?: CSSProperties
  children?: ReactNode
}

export function CopyButton({ text, label, ariaLabel, compact = false, style, children }: Props) {
  const { t } = useTranslation()
  const btnRef = useRef<HTMLButtonElement>(null)
  const tipRef = useRef<HTMLSpanElement>(null)
  const timerRef = useRef<number | undefined>()

  const report = (ok: boolean) => {
    const btn = btnRef.current
    const tip = tipRef.current
    if (!btn || !tip) return
    if (timerRef.current) window.clearTimeout(timerRef.current)
    btn.removeAttribute('data-copied')
    btn.removeAttribute('data-failed')
    let msg = ok ? t('common.copied') : t('common.copyFailed')
    if (msg === lastAnnounced) msg += '\u00A0'
    lastAnnounced = msg
    tip.textContent = ''
    void btn.offsetWidth
    btn.setAttribute(ok ? 'data-copied' : 'data-failed', '')
    requestAnimationFrame(() => {
      if (tipRef.current) tipRef.current.textContent = msg
    })
    timerRef.current = window.setTimeout(() => {
      btn.removeAttribute('data-copied')
      btn.removeAttribute('data-failed')
      if (tipRef.current) tipRef.current.textContent = ''
    }, 1800)
  }

  const handleClick = async () => {
    if (!text) return
    try {
      await navigator.clipboard.writeText(text)
      report(true)
    } catch {
      if (legacyCopy(text)) report(true)
      else report(false)
    }
  }

  const visibleText = children ?? label

  return (
    <span className="copy-wrap">
      <button
        ref={btnRef}
        type="button"
        onClick={() => { void handleClick() }}
        aria-label={visibleText ? undefined : (ariaLabel ?? t('common.copy'))}
        title={ariaLabel ?? t('common.copy')}
        className="droplet-pill"
        style={{
          minWidth: 28,
          minHeight: 28,
          padding: compact ? '4px 8px' : '5px 11px',
          display: 'inline-flex',
          alignItems: 'center',
          justifyContent: 'center',
          gap: 5,
          fontSize: 11.5,
          fontWeight: 600,
          color: 'var(--text-mute)',
          ...style,
        }}
      >
        <svg width="13" height="13" viewBox="0 0 24 24" fill="none" aria-hidden="true">
          <rect x="9" y="9" width="11" height="11" rx="2.5" stroke="currentColor" strokeWidth="1.8" />
          <path d="M6 15H5a2 2 0 0 1-2-2V5a2 2 0 0 1 2-2h8a2 2 0 0 1 2 2v1" stroke="currentColor" strokeWidth="1.8" strokeLinecap="round" />
        </svg>
        {visibleText && <span>{visibleText}</span>}
      </button>
      <span ref={tipRef} className="copy-tip" role="status" />
    </span>
  )
}
