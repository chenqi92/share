import { useEffect, useId, useRef, type ReactNode } from 'react'
import { useTranslation } from 'react-i18next'

interface Props {
  open: boolean
  title?: string
  ariaLabel?: string
  onClose: () => void
  children: ReactNode
  maxWidth?: number
  headerActions?: ReactNode
}

export function Modal({
  open,
  title,
  ariaLabel,
  onClose,
  children,
  maxWidth = 540,
  headerActions,
}: Props) {
  const { t } = useTranslation()
  const dialogRef = useRef<HTMLDialogElement>(null)
  const titleId = useId()
  const onCloseRef = useRef(onClose)
  onCloseRef.current = onClose

  useEffect(() => {
    const dialog = dialogRef.current
    if (!dialog) return
    if (open) {
      if (!dialog.open) {
        dialog.showModal()
      }
    } else if (dialog.open) {
      dialog.close()
    }
  }, [open])

  useEffect(() => {
    const dialog = dialogRef.current
    if (!dialog) return

    const handleClose = () => {
      dialog.returnValue = ''
      onCloseRef.current()
    }
    dialog.addEventListener('close', handleClose)

    // Fallback for browsers without declarative <dialog closedby="any"> support (e.g. Safari)
    let cleanupFallback: (() => void) | undefined
    if (typeof HTMLDialogElement !== 'undefined' && !('closedBy' in HTMLDialogElement.prototype)) {
      let pressedOutside = false
      const isOutside = (e: PointerEvent) => {
        const r = dialog.getBoundingClientRect()
        return e.clientX < r.left || e.clientX > r.right || e.clientY < r.top || e.clientY > r.bottom
      }
      const onPointerDown = (e: PointerEvent) => {
        pressedOutside = isOutside(e)
      }
      const onPointerUp = (e: PointerEvent) => {
        if (pressedOutside && isOutside(e)) {
          dialog.close()
        }
        pressedOutside = false
      }
      dialog.addEventListener('pointerdown', onPointerDown)
      dialog.addEventListener('pointerup', onPointerUp)
      cleanupFallback = () => {
        dialog.removeEventListener('pointerdown', onPointerDown)
        dialog.removeEventListener('pointerup', onPointerUp)
      }
    }

    return () => {
      dialog.removeEventListener('close', handleClose)
      cleanupFallback?.()
    }
  }, [])

  return (
    <dialog
      ref={dialogRef}
      {...({ closedby: 'any' } as Record<string, string>)}
      aria-labelledby={title ? titleId : undefined}
      aria-label={!title ? (ariaLabel ?? t('common.preview')) : undefined}
      style={{
        width: `min(${maxWidth}px, calc(100vw - 32px))`,
        maxHeight: 'calc(100vh - 40px)',
        margin: 'auto',
      }}
    >
      <div
        style={{
          display: 'flex',
          flexDirection: 'column',
          maxHeight: 'calc(100vh - 42px)',
          padding: '20px 22px',
          gap: 14,
        }}
      >
        <div className="flex items-center justify-between gap-3" style={{ flexShrink: 0 }}>
          {title ? (
            <h1
              id={titleId}
              className="font-display truncate"
              style={{
                margin: 0,
                fontSize: 17,
                fontWeight: 700,
                letterSpacing: '-0.015em',
                color: 'var(--text)',
              }}
            >
              {title}
            </h1>
          ) : (
            <span />
          )}
          <div className="flex items-center gap-2" style={{ marginLeft: 'auto', flexShrink: 0 }}>
            {headerActions}
            <button
              type="button"
              onClick={() => dialogRef.current?.close()}
              aria-label={t('common.close')}
              className="droplet-pill"
              style={{
                minWidth: 32,
                minHeight: 32,
                padding: '0 10px',
                display: 'inline-flex',
                alignItems: 'center',
                justifyContent: 'center',
                color: 'var(--text-mute)',
                fontSize: 15,
                lineHeight: 1,
              }}
            >
              ×
            </button>
          </div>
        </div>
        <div className="scroll-thin" style={{ overflowY: 'auto', minHeight: 0, flex: 1 }}>
          {open ? children : null}
        </div>
      </div>
    </dialog>
  )
}
