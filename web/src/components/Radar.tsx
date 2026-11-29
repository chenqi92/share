import { useId, useState } from 'react'
import { useTranslation } from 'react-i18next'
import type { MeshDevice } from '../lib/mockData'
import { Avatar } from './Avatar'

interface Props {
  devices: MeshDevice[]
  size?: number
  selectedId?: string
  meIp?: string
  meName?: string
  onSelectPeer?: (peerId: string) => void
  onDropFiles?: (peerId: string, files: File[]) => void
}

export function Radar({
  devices,
  size = 360,
  selectedId,
  meIp = '',
  meName,
  onSelectPeer,
  onDropFiles,
}: Props) {
  const { t } = useTranslation()
  const gradId = useId()
  const [dragPeerId, setDragPeerId] = useState<string | undefined>()
  const c = size / 2
  const maxR = c - 28

  return (
    <div
      style={{
        position: 'relative',
        width: size,
        height: size,
        margin: '0 auto',
        userSelect: 'none',
      }}
    >
      {/* Ambient frosted radar disc */}
      <div
        className="water-droplet"
        style={{
          position: 'absolute',
          inset: 12,
          borderRadius: '50%',
          background:
            'radial-gradient(circle at 50% 45%, rgba(56, 189, 248, 0.14) 0%, rgba(14, 165, 233, 0.04) 58%, transparent 100%)',
        }}
      />

      <svg
        viewBox={`0 0 ${size} ${size}`}
        width={size}
        height={size}
        style={{ position: 'absolute', inset: 0, pointerEvents: 'none' }}
      >
        <defs>
          <linearGradient id={gradId} x1="0" y1="0" x2="1" y2="1">
            <stop offset="0%" stopColor="var(--accent)" stopOpacity="0.85" />
            <stop offset="100%" stopColor="var(--flame)" stopOpacity="0.35" />
          </linearGradient>
        </defs>

        {/* Concentric glacier rings */}
        {[0.34, 0.67, 1].map((r, i) => (
          <circle
            key={i}
            cx={c}
            cy={c}
            r={maxR * r}
            fill="none"
            stroke="var(--border)"
            strokeWidth={i === 2 ? '1.2' : '1'}
            strokeDasharray={i === 2 ? '0' : '3 5'}
          />
        ))}

        {/* Subtle axis hairlines */}
        <line x1={c} y1={c - maxR} x2={c} y2={c + maxR} stroke="var(--border)" strokeWidth="1" opacity="0.55" />
        <line x1={c - maxR} y1={c} x2={c + maxR} y2={c} stroke="var(--border)" strokeWidth="1" opacity="0.55" />

        {/* Active connection beam */}
        {(dragPeerId || selectedId) && (() => {
          const targetId = dragPeerId ?? selectedId
          const peer = devices.find((d) => d.id === targetId)
          if (!peer) return null
          const a = ((peer.angle - 90) * Math.PI) / 180
          const x = c + Math.cos(a) * maxR * peer.dist
          const y = c + Math.sin(a) * maxR * peer.dist
          return (
            <line
              x1={c}
              y1={c}
              x2={x}
              y2={y}
              stroke={`url(#${gradId})`}
              strokeWidth={dragPeerId ? '2.4' : '1.6'}
              strokeDasharray={dragPeerId ? '0' : '4 5'}
            />
          )
        })()}
      </svg>

      {/* Glacier aqua sweep arm */}
      <div
        aria-hidden="true"
        style={{
          position: 'absolute',
          inset: 0,
          animation: 'radarSweep 6s linear infinite',
          transformOrigin: 'center',
          pointerEvents: 'none',
        }}
      >
        <div
          style={{
            position: 'absolute',
            left: c - 1,
            top: 28,
            width: 2,
            height: maxR,
            background: 'linear-gradient(to bottom, var(--accent), transparent)',
            opacity: 0.65,
            borderRadius: 9999,
          }}
        />
      </div>

      {/* Center gateway droplet */}
      <div
        className="water-droplet"
        style={{
          position: 'absolute',
          left: c - 34,
          top: c - 34,
          width: 68,
          height: 68,
          borderRadius: '50%',
          display: 'flex',
          flexDirection: 'column',
          alignItems: 'center',
          justifyContent: 'center',
          gap: 2,
          padding: 4,
          textAlign: 'center',
          pointerEvents: 'none',
        }}
      >
        <span
          className="font-display truncate"
          style={{
            maxWidth: 56,
            fontWeight: 700,
            fontSize: 12,
            letterSpacing: '-0.01em',
            color: 'var(--accent)',
          }}
        >
          {meName ? meName.split(/[\s·]+/)[0] : t('common.me')}
        </span>
        {meIp && meIp !== '—' && (
          <span
            className="truncate"
            style={{
              maxWidth: 58,
              fontFamily: '"Geist Mono", monospace',
              fontSize: 8.5,
              color: 'var(--text-faint)',
            }}
          >
            {meIp}
          </span>
        )}
      </div>

      {/* Interactive peer droplets */}
      {devices.map((d, i) => {
        const a = ((d.angle - 90) * Math.PI) / 180
        const x = c + Math.cos(a) * maxR * d.dist
        const y = c + Math.sin(a) * maxR * d.dist
        const isSel = d.id === selectedId
        const isDrag = d.id === dragPeerId
        return (
          <button
            key={d.id}
            type="button"
            onClick={() => onSelectPeer?.(d.id)}
            onDragEnter={(e) => {
              e.preventDefault()
              e.stopPropagation()
              setDragPeerId(d.id)
            }}
            onDragOver={(e) => {
              e.preventDefault()
              e.stopPropagation()
              e.dataTransfer.dropEffect = 'copy'
              if (dragPeerId !== d.id) setDragPeerId(d.id)
            }}
            onDragLeave={(e) => {
              e.preventDefault()
              e.stopPropagation()
              setDragPeerId((cur) => (cur === d.id ? undefined : cur))
            }}
            onDrop={(e) => {
              e.preventDefault()
              e.stopPropagation()
              setDragPeerId(undefined)
              const files = Array.from(e.dataTransfer?.files ?? [])
              if (files.length) onDropFiles?.(d.id, files)
              else onSelectPeer?.(d.id)
            }}
            aria-label={`${d.who} (${d.name})`}
            style={{
              position: 'absolute',
              left: x - 24,
              top: y - 24,
              width: 48,
              height: 48,
              borderRadius: '50%',
              display: 'flex',
              alignItems: 'center',
              justifyContent: 'center',
              transform: isDrag ? 'scale(1.14)' : undefined,
            }}
          >
            {d.online && (
              <span
                aria-hidden="true"
                style={{
                  position: 'absolute',
                  inset: -6,
                  borderRadius: '50%',
                  background: isDrag || isSel ? 'var(--lime-fill)' : 'var(--emerald-fill)',
                  border: isDrag ? '1.5px dashed var(--accent)' : 'none',
                  animation: 'pulseHalo 2.8s ease-out infinite',
                  animationDelay: `${i * 0.35}s`,
                  pointerEvents: 'none',
                }}
              />
            )}
            <Avatar
              initials={d.initials}
              color={d.color}
              size={42}
              ring={isDrag || isSel ? 'lime' : d.online ? 'online' : 'none'}
            />
            <span
              className="droplet-pill"
              style={{
                position: 'absolute',
                top: 48,
                left: '50%',
                transform: 'translateX(-50%)',
                padding: '2px 8px',
                fontSize: 10.5,
                fontWeight: 600,
                color: isDrag ? 'var(--accent)' : 'var(--text)',
                whiteSpace: 'nowrap',
                pointerEvents: 'none',
                display: 'inline-flex',
                alignItems: 'center',
                gap: 4,
              }}
            >
              <span>{isDrag ? t('dropZone.toPeer', { who: d.who }) : d.who}</span>
              {d.isVpn && !isDrag && (
                <span style={{ fontSize: 9, fontFamily: '"Geist Mono", monospace', color: 'var(--sky)', fontWeight: 700 }}>
                  VPN
                </span>
              )}
            </span>
          </button>
        )
      })}
    </div>
  )
}
