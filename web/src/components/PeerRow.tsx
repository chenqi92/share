import { useRef, type DragEvent } from 'react'
import { useTranslation } from 'react-i18next'
import type { MeshDevice } from '../lib/mockData'
import { Avatar } from './Avatar'
import { KindGlyph } from './KindGlyph'

interface Props {
  device: MeshDevice
  selected?: boolean
  dragOver?: boolean
  badgeCount?: number
  onSelect?: () => void
  onDrop?: (e: DragEvent<HTMLButtonElement>) => void
  onDragOver?: (over: boolean) => void
}

export function PeerRow({ device, selected, dragOver, badgeCount, onSelect, onDrop, onDragOver }: Props) {
  const { t } = useTranslation()
  const enterCount = useRef(0)

  return (
    <button
      type="button"
      onClick={onSelect}
      onDragEnter={(e) => {
        e.preventDefault()
        enterCount.current += 1
        onDragOver?.(true)
      }}
      onDragOver={(e) => {
        e.preventDefault()
        e.dataTransfer.dropEffect = 'copy'
      }}
      onDragLeave={() => {
        enterCount.current = Math.max(0, enterCount.current - 1)
        if (enterCount.current === 0) onDragOver?.(false)
      }}
      onDrop={(e) => {
        e.preventDefault()
        enterCount.current = 0
        onDragOver?.(false)
        onDrop?.(e)
      }}
      style={{
        display: 'flex',
        alignItems: 'center',
        gap: 11,
        width: '100%',
        padding: '9px 12px',
        borderRadius: 18,
        background: dragOver
          ? 'var(--lime-fill)'
          : selected
            ? 'var(--surface-strong)'
            : 'transparent',
        border: dragOver
          ? '1.5px dashed var(--accent)'
          : selected
            ? '1px solid var(--glass-border)'
            : '1px solid transparent',
        boxShadow: selected || dragOver ? 'var(--glass-rim), var(--shadow-droplet)' : 'none',
        textAlign: 'left',
        cursor: 'pointer',
      }}
    >
      <Avatar
        initials={device.initials}
        color={device.color}
        size={36}
        ring={dragOver ? 'lime' : selected ? 'lime' : 'none'}
      />
      <div className="min-w-0 flex-1">
        <div className="flex items-center gap-1.5">
          <span
            className="truncate font-display"
            style={{
              fontSize: 13.5,
              fontWeight: selected ? 700 : 600,
              color: 'var(--text)',
              letterSpacing: '-0.01em',
            }}
          >
            {device.who}
          </span>
          {device.isVpn && (
            <span
              style={{
                fontSize: 9.5,
                fontWeight: 700,
                fontFamily: '"Geist Mono", monospace',
                color: 'var(--sky)',
                background: 'var(--sky-fill)',
                border: '1px solid rgba(99, 102, 241, 0.24)',
                padding: '1px 5px',
                borderRadius: 9999,
                flexShrink: 0,
              }}
            >
              VPN
            </span>
          )}
          {dragOver && (
            <span
              style={{
                fontSize: 10,
                fontWeight: 700,
                color: 'var(--accent)',
                background: 'var(--surface)',
                padding: '1px 6px',
                borderRadius: 9999,
              }}
            >
              {t('dropZone.dropToSend')}
            </span>
          )}
        </div>
        <div
          className="flex items-center gap-1.5 truncate"
          style={{
            marginTop: 2,
            color: 'var(--text-faint)',
            fontSize: 11,
          }}
        >
          <KindGlyph kind={device.kind} size={9.5} />
          <span className="truncate">{device.os || device.name}</span>
          {device.online && device.rtt > 0 && (
            <>
              <span>·</span>
              <span style={{ fontFamily: '"Geist Mono", monospace', fontSize: 10.5 }}>{device.rtt}ms</span>
            </>
          )}
        </div>
      </div>

      {badgeCount && badgeCount > 0 ? (
        <span
          className="droplet-primary"
          style={{
            minWidth: 20,
            height: 20,
            padding: '0 6px',
            borderRadius: 9999,
            fontSize: 10.5,
            fontWeight: 700,
            display: 'inline-flex',
            alignItems: 'center',
            justifyContent: 'center',
          }}
        >
          {badgeCount}
        </span>
      ) : (
        <span
          aria-hidden
          style={{
            width: 8,
            height: 8,
            borderRadius: '50%',
            background: device.online ? 'var(--online)' : 'var(--ink-30)',
            boxShadow: device.online ? '0 0 0 3px var(--emerald-fill)' : 'none',
            flexShrink: 0,
          }}
        />
      )}
    </button>
  )
}
