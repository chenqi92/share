import { ProgressBar } from './ProgressBar'

interface Props {
  ext: string
  name: string
  size?: string
  meta?: string
  progress?: number
  width?: number
  height?: number
  inverted?: boolean
}

function extPalette(ext: string): { fg: string; bg: string } {
  const e = ext.toLowerCase()
  if (['mp4', 'mov', 'mkv', 'webm', 'm4v'].includes(e)) return { fg: '#0284C7', bg: 'rgba(14, 165, 233, 0.14)' }
  if (['mp3', 'm4a', 'wav', 'ogg', 'flac', 'aac'].includes(e)) return { fg: '#0891B2', bg: 'rgba(6, 182, 212, 0.14)' }
  if (['heic', 'jpg', 'jpeg', 'png', 'gif', 'webp', 'svg', 'avif'].includes(e)) return { fg: '#4F46E5', bg: 'rgba(99, 102, 241, 0.14)' }
  if (['pdf', 'pages', 'doc', 'docx'].includes(e)) return { fg: '#E11D48', bg: 'rgba(225, 29, 72, 0.12)' }
  if (['md', 'markdown', 'txt', 'json', 'csv', 'ts', 'js', 'py', 'swift', 'rs'].includes(e)) return { fg: '#059669', bg: 'rgba(16, 185, 129, 0.14)' }
  if (['zip', 'rar', '7z', 'tar', 'gz', 'dmg'].includes(e)) return { fg: '#0369A1', bg: 'rgba(2, 132, 199, 0.12)' }
  return { fg: 'var(--accent)', bg: 'var(--lime-fill)' }
}

export function FileCard({ ext, name, size, meta, progress, width = 42, height = 46, inverted = false }: Props) {
  const palette = extPalette(ext)
  const label = (ext || 'file').slice(0, 5)
  return (
    <div className="flex items-center gap-3 min-w-0 flex-1">
      <div
        style={{
          width,
          height,
          flexShrink: 0,
          borderRadius: 13,
          background: inverted ? 'rgba(255, 255, 255, 0.2)' : palette.bg,
          border: inverted ? '1px solid rgba(255, 255, 255, 0.35)' : '1px solid var(--border)',
          boxShadow: 'inset 0 1px 0 rgba(255, 255, 255, 0.45)',
          color: inverted ? '#ffffff' : palette.fg,
          fontFamily: '"Geist Mono", ui-monospace, monospace',
          fontWeight: 700,
          fontSize: Math.max(9.5, Math.round(width * 0.24)),
          textTransform: 'uppercase',
          letterSpacing: '0.04em',
          display: 'flex',
          alignItems: 'center',
          justifyContent: 'center',
          userSelect: 'none',
        }}
      >
        {label}
      </div>
      <div className="min-w-0 flex-1">
        <div
          className="truncate font-display"
          style={{
            fontSize: 13.5,
            fontWeight: 600,
            color: inverted ? 'inherit' : 'var(--text)',
            letterSpacing: '-0.008em',
          }}
        >
          {name}
        </div>
        {(size || meta) && (
          <div
            className="truncate"
            style={{
              fontFamily: '"Geist Mono", monospace',
              fontSize: 11,
              color: inverted ? 'rgba(255, 255, 255, 0.78)' : 'var(--text-faint)',
              marginTop: 2,
            }}
          >
            {[size, meta].filter(Boolean).join(' · ')}
          </div>
        )}
        {typeof progress === 'number' && (
          <div style={{ marginTop: 7 }}>
            <ProgressBar value={progress} state="sending" height={4} />
          </div>
        )}
      </div>
    </div>
  )
}
