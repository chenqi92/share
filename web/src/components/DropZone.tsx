import { useCallback, useRef, useState, type ReactNode } from 'react'
import { useTranslation } from 'react-i18next'

interface Props {
  selectedPeerName?: string
  disabled?: boolean
  onFiles?: (files: File[]) => void
  onPasteText?: () => void
  forceHighlight?: boolean
  children?: ReactNode
}

export function DropZone({ selectedPeerName, disabled = false, onFiles, onPasteText, forceHighlight, children }: Props) {
  const { t } = useTranslation()
  const [active, setActive] = useState(false)
  const counter = useRef(0)
  const inputRef = useRef<HTMLInputElement>(null)

  const onDragEnter = useCallback((e: React.DragEvent) => {
    e.preventDefault()
    counter.current += 1
    setActive(true)
  }, [])

  const onDragLeave = useCallback((e: React.DragEvent) => {
    e.preventDefault()
    counter.current = Math.max(0, counter.current - 1)
    if (counter.current === 0) setActive(false)
  }, [])

  const onDragOver = useCallback((e: React.DragEvent) => {
    e.preventDefault()
    e.dataTransfer.dropEffect = 'copy'
  }, [])

  const onDrop = useCallback(
    (e: React.DragEvent) => {
      e.preventDefault()
      counter.current = 0
      setActive(false)
      const files = Array.from(e.dataTransfer.files ?? [])
      if (files.length && !disabled) onFiles?.(files)
    },
    [onFiles, disabled],
  )

  const highlight = active || !!forceHighlight

  return (
    <div
      onDragEnter={onDragEnter}
      onDragLeave={onDragLeave}
      onDragOver={onDragOver}
      onDrop={onDrop}
      className="water-droplet"
      style={{
        position: 'relative',
        flex: 1,
        minHeight: 300,
        borderRadius: 26,
        border: highlight ? '2px dashed var(--accent)' : undefined,
        background: highlight ? 'var(--lime-fill)' : undefined,
        display: 'flex',
        flexDirection: 'column',
        alignItems: 'center',
        justifyContent: 'center',
        gap: 14,
        padding: '32px 24px',
        textAlign: 'center',
      }}
    >
      <input
        ref={inputRef}
        type="file"
        disabled={disabled}
        multiple
        hidden
        onChange={(e) => {
          const files = Array.from(e.target.files ?? [])
          if (files.length && !disabled) onFiles?.(files)
          if (inputRef.current) inputRef.current.value = ''
        }}
      />

      <div
        className="droplet-pill"
        aria-hidden="true"
        style={{
          width: 52,
          height: 52,
          display: 'flex',
          alignItems: 'center',
          justifyContent: 'center',
          color: 'var(--accent)',
        }}
      >
        <svg width="24" height="24" viewBox="0 0 24 24" fill="none">
          <path d="M12 16V4m0 0-4.5 4.5M12 4l4.5 4.5" stroke="currentColor" strokeWidth="2" strokeLinecap="round" strokeLinejoin="round" />
          <path d="M4 16.5v1.5A2 2 0 0 0 6 20h12a2 2 0 0 0 2-2v-1.5" stroke="currentColor" strokeWidth="2" strokeLinecap="round" />
        </svg>
      </div>

      <div
        className="font-display"
        style={{
          fontSize: 'clamp(22px, 2.8vw, 30px)',
          lineHeight: 1.15,
          fontWeight: 700,
          letterSpacing: '-0.02em',
          color: 'var(--text)',
        }}
      >
        {highlight
          ? selectedPeerName
            ? t('dropZone.toPeer', { who: selectedPeerName })
            : t('dropZone.dropAnything')
          : t('dropZone.dragAnythingHere')}
      </div>

      <p style={{ margin: 0, maxWidth: 420, fontSize: 13, color: 'var(--text-mute)' }}>
        {selectedPeerName
          ? t('dropZone.targetHint', { who: selectedPeerName })
          : t('dropZone.defaultHint')}
      </p>

      <div className="flex flex-wrap gap-2.5 justify-center" style={{ marginTop: 4 }}>
        <button
          type="button"
          disabled={disabled}
          onClick={() => inputRef.current?.click()}
          className="droplet-primary"
          style={{
            padding: '10px 20px',
            borderRadius: 9999,
            fontWeight: 600,
            fontSize: 13,
            opacity: disabled ? 0.5 : 1,
          }}
        >
          {t('dropZone.chooseFiles')}
        </button>
        {onPasteText && (
          <button
            type="button"
            onClick={onPasteText}
            className="droplet-pill"
            style={{
              padding: '10px 18px',
              color: 'var(--text)',
              fontWeight: 600,
              fontSize: 13,
            }}
          >
            {t('dropZone.pasteTextLink')}
          </button>
        )}
      </div>

      {children}
    </div>
  )
}
