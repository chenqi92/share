import { useEffect, useMemo, useState, type ReactNode } from 'react'
import { useTranslation } from 'react-i18next'
import { analyzeMessageComplexity } from '../lib/mathNormalize'
import type { HistoryEntry, TransferRow } from '../lib/mockData'
import {
  classifyMedia,
  extractExt,
  resolveMedia,
  saveMediaToDisk,
  shouldAutoResolve,
  type ResolvedMedia,
} from '../lib/mediaCache'
import { CopyButton } from './CopyButton'
import { FileCard } from './FileCard'
import { Modal } from './Modal'
import { ProgressBar } from './ProgressBar'
import { RichMarkdown, renderRichInline } from './RichMarkdown'

// ─── CSV Table Preview ────────────────────────────────────────────────

function parseCsvRows(raw: string, maxRows: number): string[][] {
  const lines = raw.replace(/\r\n/g, '\n').split('\n').filter((l) => l.trim().length > 0).slice(0, maxRows)
  return lines.map((line) => {
    const cells: string[] = []
    let cur = ''
    let inQuotes = false
    for (let i = 0; i < line.length; i++) {
      const ch = line[i]
      if (ch === '"') {
        if (inQuotes && line[i + 1] === '"') {
          cur += '"'
          i += 1
        } else {
          inQuotes = !inQuotes
        }
      } else if (ch === ',' && !inQuotes) {
        cells.push(cur.trim())
        cur = ''
      } else {
        cur += ch
      }
    }
    cells.push(cur.trim())
    return cells
  })
}

function CsvTableView({ source, maxRows = 10 }: { source: string; maxRows?: number }) {
  const rows = parseCsvRows(source, maxRows)
  if (!rows.length) return null
  const [head, ...body] = rows
  return (
    <div tabIndex={0} role="region" aria-label="CSV table" className="md-table-wrap scroll-thin">
      <table className="md-table">
        <thead>
          <tr>
            {head.map((cell, idx) => (
              <th key={idx}>{cell}</th>
            ))}
          </tr>
        </thead>
        <tbody>
          {body.map((row, rIdx) => (
            <tr key={rIdx}>
              {row.map((cell, cIdx) => (
                <td key={cIdx} style={{ whiteSpace: 'nowrap' }}>{cell}</td>
              ))}
            </tr>
          ))}
        </tbody>
      </table>
    </div>
  )
}

// ─── Action Pill Helper ───────────────────────────────────────────────

function ActionPill({
  label,
  onClick,
  danger,
  primary,
  children,
}: {
  label: string
  onClick: () => void
  danger?: boolean
  primary?: boolean
  children?: ReactNode
}) {
  return (
    <button
      type="button"
      onClick={onClick}
      title={label}
      className={primary ? 'droplet-primary' : 'droplet-pill'}
      style={{
        minHeight: 28,
        padding: '4px 10px',
        borderRadius: 9999,
        fontSize: 11.5,
        fontWeight: 600,
        color: primary ? '#ffffff' : danger ? 'var(--error)' : 'var(--text-mute)',
        display: 'inline-flex',
        alignItems: 'center',
        gap: 4,
      }}
    >
      {children}
      <span>{label}</span>
    </button>
  )
}

// ─── Main Media & Document Bubble / Card Component ────────────────────

interface Props {
  entry: HistoryEntry
  mode: 'live' | 'mock'
  transfer?: TransferRow
  compact?: boolean
  onCancel?: () => void
  onRetry?: () => void
  onDelete?: () => void
}

export function MediaDocumentPreview({
  entry,
  mode,
  transfer,
  compact = false,
  onCancel,
  onRetry,
  onDelete,
}: Props) {
  const { t } = useTranslation()
  const category = classifyMedia(entry)
  const ext = extractExt(entry.name, entry.ext)
  const mine = entry.dir === 'outgoing'

  const effectiveStatus: HistoryEntry['status'] =
    transfer?.state === 'sending' || transfer?.state === 'receiving'
      ? 'transferring'
      : transfer?.state === 'queued'
        ? 'queued'
        : transfer?.state === 'failed'
          ? 'failed'
          : transfer?.state === 'done'
            ? 'done'
            : entry.status

  const progress = transfer?.progress ?? entry.progress ?? (effectiveStatus === 'done' ? 100 : 0)
  const errorText = transfer?.statusDetail ?? entry.error

  const [media, setMedia] = useState<ResolvedMedia | undefined>()
  const [loading, setLoading] = useState(false)
  const [mediaFailed, setMediaFailed] = useState(false)
  const [expanded, setExpanded] = useState(false)
  const [textExpanded, setTextExpanded] = useState(false)

  const textAnalysis = useMemo(
    () => (entry.kind === 'text' ? analyzeMessageComplexity(entry.content ?? '') : null),
    [entry.kind, entry.content],
  )

  const autoLoad = shouldAutoResolve({ ...entry, status: effectiveStatus }, category)

  useEffect(() => {
    let cancelled = false
    setMediaFailed(false)
    if (!autoLoad || entry.kind === 'text') return
    setLoading(true)
    resolveMedia(entry, mode)
      .then((res) => {
        if (!cancelled) setMedia(res)
      })
      .catch(() => {
        if (!cancelled) setMediaFailed(true)
      })
      .finally(() => {
        if (!cancelled) setLoading(false)
      })
    return () => {
      cancelled = true
    }
  }, [entry.id, effectiveStatus, autoLoad, mode, entry.kind])

  const triggerManualLoad = () => {
    setLoading(true)
    setMediaFailed(false)
    resolveMedia(entry, mode)
      .then((res) => setMedia(res))
      .catch(() => setMediaFailed(true))
      .finally(() => setLoading(false))
  }

  const handleSave = () => {
    void saveMediaToDisk(entry, mode)
  }

  // ── 1) Text Message Bubble / Collapsible Frosted Document Card ──
  if (entry.kind === 'text' && textAnalysis) {
    const rawBody = entry.content ?? ''
    const { normalizedText, lineCount, isStructuredCard, shouldAutoCollapse } = textAnalysis
    const canCollapse = shouldAutoCollapse || compact
    const isCollapsed = canCollapse && !textExpanded

    return (
      <div
        className="msg-card"
        style={{
          display: 'flex',
          flexDirection: 'column',
          alignItems: mine && !compact ? 'flex-end' : 'flex-start',
          gap: 5,
          width: compact ? '100%' : undefined,
          maxWidth: compact ? '100%' : isStructuredCard ? 'min(620px, 78%)' : 'min(560px, 74%)',
        }}
      >
        {isStructuredCard ? (
          /* High-contrast readable frosted glass card for long / rich / math / mermaid / table messages */
          <div
            className="water-droplet"
            style={{
              width: '100%',
              padding: '14px 16px 12px',
              borderRadius: 22,
              borderBottomRightRadius: mine && !compact ? 8 : 22,
              borderBottomLeftRadius: !mine && !compact ? 8 : 22,
              borderColor: mine && !compact ? 'rgba(56, 189, 248, 0.42)' : undefined,
              color: 'var(--text)',
              display: 'flex',
              flexDirection: 'column',
              gap: 8,
            }}
          >
            <div
              className={isCollapsed ? 'msg-teaser-collapsed' : undefined}
              {...(isCollapsed ? ({ inert: '' } as Record<string, string>) : {})}
              style={{ wordBreak: 'break-word' }}
            >
              <RichMarkdown source={normalizedText} skipMathNormalize />
            </div>

            {canCollapse ? (
              <div
                className="flex items-center justify-between gap-2 flex-wrap"
                style={{
                  paddingTop: 8,
                  borderTop: '1px solid var(--border)',
                }}
              >
                <div className="flex items-center gap-2">
                  <button
                    type="button"
                    onClick={() => setTextExpanded((v) => !v)}
                    className="droplet-pill"
                    style={{
                      padding: '4px 11px',
                      fontSize: 11.5,
                      fontWeight: 600,
                      color: 'var(--accent)',
                    }}
                  >
                    {textExpanded
                      ? t('media.collapseText')
                      : t('media.expandLines', { n: lineCount })}
                  </button>
                  <button
                    type="button"
                    onClick={() => setExpanded(true)}
                    className="droplet-pill"
                    style={{
                      padding: '4px 11px',
                      fontSize: 11.5,
                      fontWeight: 600,
                      color: 'var(--text-mute)',
                    }}
                  >
                    {t('media.readerView')}
                  </button>
                </div>
                <span style={{ fontFamily: '"Geist Mono", monospace', fontSize: 10, color: 'var(--text-faint)' }}>
                  {entry.time}
                </span>
              </div>
            ) : (
              <div
                style={{
                  fontFamily: '"Geist Mono", monospace',
                  fontSize: 10,
                  color: 'var(--text-faint)',
                  textAlign: 'right',
                }}
              >
                {entry.time}
              </div>
            )}
          </div>
        ) : (
          /* Short conversational bubble */
          <div
            style={{
              padding: '10px 15px',
              borderRadius: 20,
              borderBottomRightRadius: mine && !compact ? 6 : 20,
              borderBottomLeftRadius: !mine && !compact ? 6 : 20,
              background: mine && !compact ? 'var(--outgoing-bg)' : 'var(--incoming-bg)',
              color: mine && !compact ? 'var(--outgoing-text)' : 'var(--text)',
              border: mine && !compact ? '1px solid rgba(255,255,255,0.26)' : '1px solid var(--glass-border)',
              boxShadow: 'var(--glass-rim), var(--shadow-droplet)',
              backdropFilter: 'blur(24px) saturate(180%)',
              WebkitBackdropFilter: 'blur(24px) saturate(180%)',
              fontSize: 13.5,
              lineHeight: 1.55,
              whiteSpace: 'pre-wrap',
              wordBreak: 'break-word',
              width: compact ? '100%' : undefined,
            }}
          >
            <div>{renderRichInline(normalizedText)}</div>
            <div
              style={{
                marginTop: 4,
                fontFamily: '"Geist Mono", monospace',
                fontSize: 10,
                opacity: 0.68,
                textAlign: 'right',
              }}
            >
              {entry.time}
            </div>
          </div>
        )}

        <div className="msg-actions flex items-center gap-1.5 flex-wrap">
          <CopyButton text={rawBody} compact label={t('common.copy')} />
          {isStructuredCard && (
            <ActionPill label={t('media.readerView')} onClick={() => setExpanded(true)} />
          )}
          {effectiveStatus === 'failed' && onRetry && (
            <ActionPill label={t('common.retry')} primary onClick={onRetry} />
          )}
          {onDelete && <ActionPill label={t('common.delete')} danger onClick={onDelete} />}
        </div>

        {/* Full Rich Document Reader Modal for Long / Structured Messages */}
        <Modal
          open={expanded}
          title={t('media.readerView')}
          onClose={() => setExpanded(false)}
          maxWidth={840}
          headerActions={<CopyButton text={rawBody} compact label={t('common.copy')} />}
        >
          <div style={{ padding: '4px 8px 12px', color: 'var(--text)' }}>
            <RichMarkdown source={normalizedText} skipMathNormalize />
          </div>
        </Modal>
      </div>
    )
  }

  // ── 2) File / Rich Media Card ──
  const displayName = entry.name || (entry.count ? t('history.imageCount', { n: entry.count }) : t('notify.fileFallback'))
  const canDownload = effectiveStatus === 'done'
  const isTransferring = effectiveStatus === 'transferring' || effectiveStatus === 'queued'
  const isFailed = effectiveStatus === 'failed'
  const hasExpandableModal =
    effectiveStatus === 'done' &&
    !mediaFailed &&
    Boolean(
      (category === 'image' && media?.url) ||
      (category === 'video' && media?.url) ||
      (category === 'pdf' && media?.url) ||
      ((category === 'markdown' || category === 'code' || category === 'csv') && media?.text),
    )

  return (
    <div
      className="msg-card"
      style={{
        display: 'flex',
        flexDirection: 'column',
        alignItems: mine && !compact ? 'flex-end' : 'flex-start',
        gap: 6,
        width: compact ? '100%' : undefined,
        maxWidth: compact ? '100%' : 'min(84%, 560px)',
      }}
    >
      <div
        className="water-droplet"
        style={{
          width: compact ? '100%' : 'min(100%, 480px)',
          minWidth: compact ? 0 : 270,
          borderRadius: 22,
          padding: 13,
          display: 'flex',
          flexDirection: 'column',
          gap: 10,
          borderColor: mine && !compact ? 'rgba(56, 189, 248, 0.34)' : undefined,
        }}
      >
        {/* Inline Video Player */}
        {category === 'video' && effectiveStatus === 'done' && !mediaFailed && (
          media?.url ? (
            <div style={{ borderRadius: 16, overflow: 'hidden', background: '#050C18', border: '1px solid var(--border)' }}>
              <video
                src={media.url}
                controls
                preload="metadata"
                playsInline
                onError={() => setMediaFailed(true)}
                style={{ display: 'block', width: '100%', maxHeight: compact ? 190 : 280, objectFit: 'contain' }}
              />
            </div>
          ) : mode === 'mock' ? (
            <div
              style={{
                height: compact ? 140 : 176,
                borderRadius: 16,
                background: 'linear-gradient(135deg, #082F49 0%, #0284C7 55%, #38BDF8 100%)',
                display: 'flex',
                flexDirection: 'column',
                alignItems: 'center',
                justifyContent: 'center',
                gap: 8,
                color: '#F0F9FF',
                position: 'relative',
                overflow: 'hidden',
              }}
            >
              <div
                style={{
                  width: 44,
                  height: 44,
                  borderRadius: '50%',
                  background: 'rgba(255,255,255,0.22)',
                  backdropFilter: 'blur(8px)',
                  border: '1px solid rgba(255,255,255,0.45)',
                  display: 'flex',
                  alignItems: 'center',
                  justifyContent: 'center',
                }}
              >
                <svg width="18" height="18" viewBox="0 0 24 24" fill="currentColor" aria-hidden="true">
                  <path d="M8 5.5v13l11-6.5-11-6.5Z" />
                </svg>
              </div>
              <span style={{ fontSize: 11.5, fontWeight: 600, opacity: 0.9 }}>{displayName}</span>
            </div>
          ) : !autoLoad && !loading ? (
            <button
              type="button"
              onClick={triggerManualLoad}
              className="droplet-pill"
              style={{ padding: '10px 14px', fontSize: 12.5, fontWeight: 600, color: 'var(--accent)' }}
            >
              ▶ {t('media.loadPreview')}
            </button>
          ) : null
        )}

        {/* Inline Image Thumbnail -> Click opens Lightbox <dialog> */}
        {category === 'image' && effectiveStatus === 'done' && !mediaFailed && media?.url && (
          <button
            type="button"
            onClick={() => setExpanded(true)}
            aria-label={t('media.lightboxLabel', { name: displayName })}
            style={{
              display: 'block',
              width: '100%',
              borderRadius: 16,
              overflow: 'hidden',
              border: '1px solid var(--border)',
              background: 'var(--ink-06)',
              cursor: 'zoom-in',
            }}
          >
            <img
              src={media.url}
              alt={displayName}
              loading="lazy"
              onError={() => setMediaFailed(true)}
              style={{
                display: 'block',
                width: '100%',
                maxHeight: compact ? 180 : 280,
                objectFit: 'cover',
              }}
            />
          </button>
        )}

        {/* Inline Audio Player */}
        {category === 'audio' && effectiveStatus === 'done' && !mediaFailed && media?.url && (
          <audio
            src={media.url}
            controls
            preload="metadata"
            onError={() => setMediaFailed(true)}
            style={{ width: '100%', height: 38 }}
          />
        )}

        {/* Inline PDF Reader */}
        {category === 'pdf' && effectiveStatus === 'done' && !mediaFailed && media?.url && (
          <div style={{ borderRadius: 14, overflow: 'hidden', border: '1px solid var(--border)', background: '#ffffff' }}>
            <iframe
              src={media.url}
              title={displayName}
              style={{ display: 'block', width: '100%', height: compact ? 200 : 280, border: 'none' }}
            />
          </div>
        )}

        {/* Inline Rich Markdown Preview (with Math, Mermaid, Tables, Callouts) */}
        {category === 'markdown' && effectiveStatus === 'done' && media?.text && (
          <div
            className="scroll-thin"
            style={{
              maxHeight: compact ? 175 : 240,
              overflowY: 'auto',
              padding: '12px 14px',
              borderRadius: 15,
              background: 'var(--surface)',
              border: '1px solid var(--border)',
              color: 'var(--text)',
            }}
          >
            <RichMarkdown source={media.text} />
          </div>
        )}

        {/* Inline CSV Table Preview */}
        {category === 'csv' && effectiveStatus === 'done' && media?.text && (
          <CsvTableView source={media.text} maxRows={8} />
        )}

        {/* Inline Code / Text / JSON Preview */}
        {category === 'code' && effectiveStatus === 'done' && media?.text && (
          <pre
            className="scroll-thin"
            style={{
              margin: 0,
              maxHeight: compact ? 150 : 210,
              overflow: 'auto',
              padding: '11px 13px',
              borderRadius: 14,
              background: 'var(--surface)',
              border: '1px solid var(--border)',
              color: 'var(--text)',
              fontFamily: '"Geist Mono", ui-monospace, monospace',
              fontSize: 12,
              lineHeight: 1.55,
              whiteSpace: 'pre-wrap',
              wordBreak: 'break-word',
            }}
          >
            <code>{media.text}</code>
          </pre>
        )}

        {loading && (
          <div style={{ fontSize: 12, color: 'var(--text-faint)', padding: '4px 2px' }}>
            {t('media.loading')}
          </div>
        )}

        {/* File Metadata Row */}
        <div className="flex items-center justify-between gap-3">
          <FileCard
            ext={ext || (entry.kind === 'image' ? 'img' : 'file')}
            name={displayName}
            size={entry.size}
            meta={[
              transfer?.speed,
              transfer?.eta ? `ETA ${transfer.eta}` : undefined,
              media?.truncated ? t('media.truncated') : undefined,
              entry.time,
            ]
              .filter(Boolean)
              .join(' · ')}
            width={38}
            height={42}
          />

          {isTransferring && (
            <span
              style={{
                fontFamily: '"Geist Mono", monospace',
                fontSize: 11.5,
                fontWeight: 600,
                color: 'var(--accent)',
                flexShrink: 0,
              }}
            >
              {progress}%
            </span>
          )}
        </div>

        {/* Live Transfer Progress */}
        {isTransferring && (
          <ProgressBar
            value={progress}
            state={transfer?.state ?? (entry.dir === 'incoming' ? 'receiving' : 'sending')}
            height={5}
          />
        )}

        {/* Error / Status Detail */}
        {errorText && (
          <div style={{ fontSize: 12, color: isFailed ? 'var(--error)' : 'var(--text-mute)' }}>
            {errorText}
          </div>
        )}
      </div>

      {/* Hover / Focus / Touch Action Pills */}
      <div className="msg-actions flex items-center gap-1.5 flex-wrap">
        {(category === 'markdown' || category === 'code' || category === 'csv') && media?.text && (
          <CopyButton text={media.text} compact label={t('media.copyContent')} />
        )}
        {hasExpandableModal && (
          <ActionPill
            label={category === 'image' ? t('common.preview') : t('media.expandReader')}
            onClick={() => setExpanded(true)}
          />
        )}
        {category === 'pdf' && media?.url && (
          <ActionPill
            label={t('common.openNewTab')}
            onClick={() => {
              window.open(media.url, '_blank', 'noopener,noreferrer')
            }}
          />
        )}
        {canDownload && (
          <ActionPill label={t('common.download')} onClick={handleSave} />
        )}
        {isTransferring && onCancel && (
          <ActionPill label={t('common.cancel')} onClick={onCancel} />
        )}
        {isFailed && onRetry && mine && (
          <ActionPill label={t('common.retry')} primary onClick={onRetry} />
        )}
        {onDelete && (
          <ActionPill label={t('common.delete')} danger onClick={onDelete} />
        )}
      </div>

      {/* Full-size Native <dialog> Lightbox / PDF / Document Reader */}
      <Modal
        open={expanded}
        title={t('media.readerTitle', { name: displayName })}
        onClose={() => setExpanded(false)}
        maxWidth={category === 'image' || category === 'pdf' || category === 'video' ? 940 : 840}
        headerActions={
          <div className="flex items-center gap-2">
            {(category === 'markdown' || category === 'code' || category === 'csv') && media?.text && (
              <CopyButton text={media.text} compact label={t('common.copy')} />
            )}
            {category === 'pdf' && media?.url && (
              <ActionPill
                label={t('common.openNewTab')}
                onClick={() => window.open(media.url, '_blank', 'noopener,noreferrer')}
              />
            )}
            <ActionPill label={t('common.download')} primary onClick={handleSave} />
          </div>
        }
      >
        {category === 'image' && media?.url && (
          <div style={{ display: 'flex', justifyContent: 'center', alignItems: 'center', minHeight: 240 }}>
            <img
              src={media.url}
              alt={displayName}
              style={{ maxWidth: '100%', maxHeight: '76vh', borderRadius: 16, objectFit: 'contain' }}
            />
          </div>
        )}
        {category === 'video' && media?.url && (
          <video
            src={media.url}
            controls
            autoPlay
            playsInline
            style={{ width: '100%', maxHeight: '76vh', borderRadius: 16, background: '#050C18' }}
          />
        )}
        {category === 'pdf' && media?.url && (
          <iframe
            src={media.url}
            title={displayName}
            style={{ width: '100%', height: '76vh', border: 'none', borderRadius: 14, background: '#ffffff' }}
          />
        )}
        {category === 'markdown' && media?.text && (
          <div style={{ padding: '4px 8px' }}>
            <RichMarkdown source={media.text} />
          </div>
        )}
        {category === 'csv' && media?.text && (
          <CsvTableView source={media.text} maxRows={200} />
        )}
        {category === 'code' && media?.text && (
          <pre
            className="scroll-thin"
            style={{
              margin: 0,
              padding: 16,
              borderRadius: 16,
              background: 'var(--ink-06)',
              border: '1px solid var(--border)',
              fontFamily: '"Geist Mono", ui-monospace, monospace',
              fontSize: 12.5,
              lineHeight: 1.6,
              whiteSpace: 'pre-wrap',
              wordBreak: 'break-word',
            }}
          >
            <code>{media.text}</code>
          </pre>
        )}
      </Modal>
    </div>
  )
}
