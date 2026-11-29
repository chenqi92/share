import { useCallback, useEffect, useId, useMemo, useRef, useState } from 'react'
import { useTranslation } from 'react-i18next'
import { Avatar } from '../components/Avatar'
import { EmojiPickerPopover } from '../components/EmojiPickerPopover'
import { IconBtn } from '../components/IconBtn'
import { KindGlyph } from '../components/KindGlyph'
import { MediaDocumentPreview } from '../components/MediaDocumentPreview'
import { MeshDropLockup } from '../components/MeshDropLogo'
import { Modal } from '../components/Modal'
import { PeerRow } from '../components/PeerRow'
import { ProgressBar } from '../components/ProgressBar'
import { Radar } from '../components/Radar'
import { VoiceRecorderBar } from '../components/VoiceRecorderBar'
import { useEngine } from '../hooks/useEngine'
import { useTheme, type ThemeMode } from '../hooks/useTheme'
import type { HistoryEntry, MeshDevice, TransferRow } from '../lib/mockData'
import { ClipboardPage } from './ClipboardPage'
import { SettingsPage } from './SettingsPage'
import { TransferPage } from './TransferPage'

export type WorkspaceView = 'chat' | 'radar' | 'clipboard' | 'transfers' | 'settings'

function readInitialWorkspaceView(fallback?: WorkspaceView): WorkspaceView {
  if (fallback) return fallback
  if (typeof window !== 'undefined') {
    const p = new URLSearchParams(window.location.search)
    const v = p.get('view') ?? p.get('screen')
    if (v === 'radar') return 'radar'
  }
  return 'chat'
}

function matchesPeer(entry: HistoryEntry, peer: MeshDevice): boolean {
  if (entry.peerId && entry.peerId === peer.id) return true
  return entry.peer === peer.who || entry.peer === peer.name || entry.peer === peer.id
}

function transferMatchesPeer(tr: TransferRow, peer: MeshDevice): boolean {
  if (tr.peerId && tr.peerId === peer.id) return true
  const target = tr.from === '我' ? tr.to : tr.from
  return target === peer.who || target === peer.name || target === peer.id
}

export function MainPage({ initialView }: { initialView?: WorkspaceView }) {
  const { t } = useTranslation()
  const { mode: themeMode, setMode: setThemeMode, actual: actualTheme } = useTheme()
  const attachPopoverId = `attach-pop-${useId().replace(/:/g, '')}`
  const attachPanelRef = useRef<HTMLDivElement>(null)

  const devices = useEngine((s) => s.devices)
  const me = useEngine((s) => s.me)
  const historyDays = useEngine((s) => s.history)
  const transfers = useEngine((s) => s.transfers)
  const vpnStatus = useEngine((s) => s.vpnStatus)
  const selectedPeerId = useEngine((s) => s.selectedPeerId)
  const selectPeer = useEngine((s) => s.selectPeer)
  const sendText = useEngine((s) => s.sendText)
  const sendFiles = useEngine((s) => s.sendFiles)
  const pushClipboard = useEngine((s) => s.pushClipboard)
  const cancelTransfer = useEngine((s) => s.cancelTransfer)
  const retryTransfer = useEngine((s) => s.retryTransfer)
  const deleteHistoryItem = useEngine((s) => s.deleteHistoryItem)
  const addVpnPeer = useEngine((s) => s.addVpnPeer)
  const removeVpnPeer = useEngine((s) => s.removeVpnPeer)
  const mode = useEngine((s) => s.mode)
  const conn = useEngine((s) => s.conn)

  const [view, setView] = useState<WorkspaceView>(() => readInitialWorkspaceView(initialView))
  const [mobileRailOpen, setMobileRailOpen] = useState(false)
  const [dragOverPeer, setDragOverPeer] = useState<string | undefined>()
  const [paneDragActive, setPaneDragActive] = useState(false)
  const paneDragCounter = useRef(0)

  const [draft, setDraft] = useState('')
  const [sending, setSending] = useState(false)
  const [recordingVoice, setRecordingVoice] = useState(false)
  const [statusNote, setStatusNote] = useState<string | undefined>()
  const noteTimer = useRef<number | undefined>()
  const shareHandled = useRef(false)

  // File inputs for categorized & universal media picker
  const fileInputRef = useRef<HTMLInputElement>(null)
  const mediaInputRef = useRef<HTMLInputElement>(null)
  const audioInputRef = useRef<HTMLInputElement>(null)
  const docInputRef = useRef<HTMLInputElement>(null)
  const textareaRef = useRef<HTMLTextAreaElement>(null)
  const streamEndRef = useRef<HTMLDivElement>(null)

  // VPN Quick-Connect Modal
  const [vpnModalOpen, setVpnModalOpen] = useState(false)
  const [vpnInput, setVpnInput] = useState('')
  const [vpnError, setVpnError] = useState<string | undefined>()
  const [vpnBusy, setVpnBusy] = useState(false)

  const selected: MeshDevice | undefined = useMemo(
    () => devices.find((d) => d.id === selectedPeerId) ?? devices.find((d) => d.online) ?? devices[0],
    [devices, selectedPeerId],
  )

  const activeTransfers = useMemo(
    () => transfers.filter((tr) => tr.state === 'sending' || tr.state === 'receiving' || tr.state === 'queued'),
    [transfers],
  )

  const flashNote = useCallback((msg: string) => {
    setStatusNote(msg)
    if (noteTimer.current) window.clearTimeout(noteTimer.current)
    noteTimer.current = window.setTimeout(() => setStatusNote(undefined), 3200)
  }, [])

  // Web Share Target prefill (?share_title / ?share_text / ?share_url)
  useEffect(() => {
    if (shareHandled.current) return
    const q = new URLSearchParams(window.location.search)
    const shared = [q.get('share_title'), q.get('share_text'), q.get('share_url')].filter(Boolean).join('\n')
    if (shared) {
      shareHandled.current = true
      setDraft(shared)
      setView('chat')
    }
  }, [])

  // Build unified chronological multimedia stream for the selected peer
  const peerStream = useMemo((): HistoryEntry[] => {
    if (!selected) return []
    const allHistory = historyDays.flatMap((d) => d.items).filter((e) => matchesPeer(e, selected))
    const seenIds = new Set(allHistory.map((e) => e.id))

    const orphanTransfers: HistoryEntry[] = transfers
      .filter((tr) => !seenIds.has(tr.id) && transferMatchesPeer(tr, selected))
      .map((tr) => ({
        id: tr.id,
        dir: tr.from === '我' ? 'outgoing' : 'incoming',
        peer: selected.who,
        peerId: selected.id,
        time: tr.eta ? `ETA ${tr.eta}` : '',
        kind: 'file',
        name: tr.name,
        size: tr.size,
        sizeBytes: tr.totalBytes,
        ext: tr.ext,
        progress: tr.progress,
        status:
          tr.state === 'sending' || tr.state === 'receiving'
            ? 'transferring'
            : tr.state === 'queued'
              ? 'queued'
              : tr.state === 'done'
                ? 'done'
                : 'failed',
        error: tr.statusDetail,
      }))

    return [...orphanTransfers, ...allHistory].reverse()
  }, [historyDays, transfers, selected])

  useEffect(() => {
    if (view === 'chat') {
      streamEndRef.current?.scrollIntoView({ behavior: 'smooth', block: 'end' })
    }
  }, [peerStream.length, selected?.id, view])

  const handleSendFiles = useCallback(
    async (peerId: string, files: File[]) => {
      if (!files.length) return
      const peer = devices.find((d) => d.id === peerId)
      selectPeer(peerId)
      setView('chat')
      setSending(true)
      try {
        await sendFiles(peerId, files)
        flashNote(t('toast.filesQueued', { count: files.length, who: peer?.who ?? peerId }))
      } catch (e) {
        flashNote(t('toast.sendFailed', { error: (e as Error).message }))
      } finally {
        setSending(false)
      }
    },
    [devices, selectPeer, sendFiles, flashNote, t],
  )

  const handleSendDraft = async () => {
    const content = draft.trim()
    if (!content || !selected || sending) return
    setSending(true)
    setDraft('')
    try {
      await sendText(selected.id, content)
    } catch (e) {
      setDraft(content)
      flashNote(t('toast.sendFailed', { error: (e as Error).message }))
    } finally {
      setSending(false)
    }
  }

  const handleInsertEmoji = (emoji: string) => {
    const el = textareaRef.current
    if (!el) {
      setDraft((prev) => prev + emoji)
      return
    }
    const start = el.selectionStart ?? draft.length
    const end = el.selectionEnd ?? draft.length
    const next = draft.slice(0, start) + emoji + draft.slice(end)
    setDraft(next)
    requestAnimationFrame(() => {
      el.focus()
      const cursor = start + emoji.length
      el.setSelectionRange(cursor, cursor)
    })
  }

  const handleQuickPushClipboard = async () => {
    if (!selected) return
    try {
      const clipText = await navigator.clipboard?.readText()
      if (clipText && clipText.trim()) {
        await pushClipboard(selected.id, clipText.trim())
        flashNote(t('workspace.clipboardPushed', { who: selected.who }))
        return
      }
      flashNote(t('workspace.clipboardEmpty'))
    } catch {
      setView('clipboard')
    }
  }

  const handleSubmitVpnModal = async () => {
    if (!vpnInput.trim() || vpnBusy) return
    setVpnError(undefined)
    setVpnBusy(true)
    try {
      const ep = await addVpnPeer(vpnInput)
      setVpnInput('')
      setVpnModalOpen(false)
      flashNote(t('vpn.connectedToast', { endpoint: ep }))
    } catch (e) {
      setVpnError((e as Error).message)
    } finally {
      setVpnBusy(false)
    }
  }

  const closeAttachPopover = () => {
    try {
      ;(attachPanelRef.current as (HTMLDivElement & { hidePopover?: () => void }) | null)?.hidePopover?.()
    } catch {
      /* ignore */
    }
  }

  const cycleTheme = () => {
    const next: ThemeMode = themeMode === 'system'
      ? (actualTheme === 'dark' ? 'light' : 'dark')
      : 'system'
    setThemeMode(next)
  }

  // Pane drag handlers
  const onPaneDragEnter = (e: React.DragEvent) => {
    e.preventDefault()
    if (!e.dataTransfer?.types?.includes('Files')) return
    paneDragCounter.current += 1
    setPaneDragActive(true)
  }
  const onPaneDragOver = (e: React.DragEvent) => {
    e.preventDefault()
    e.dataTransfer.dropEffect = 'copy'
  }
  const onPaneDragLeave = (e: React.DragEvent) => {
    e.preventDefault()
    paneDragCounter.current = Math.max(0, paneDragCounter.current - 1)
    if (paneDragCounter.current === 0) setPaneDragActive(false)
  }
  const onPaneDrop = (e: React.DragEvent) => {
    e.preventDefault()
    paneDragCounter.current = 0
    setPaneDragActive(false)
    const files = Array.from(e.dataTransfer?.files ?? [])
    if (!files.length) return
    const targetPeerId = selected?.id ?? devices[0]?.id
    if (!targetPeerId) {
      flashNote(t('toast.noDevice'))
      return
    }
    void handleSendFiles(targetPeerId, files)
  }

  const onlineDevices = devices.filter((d) => d.online)
  const offlineDevices = devices.filter((d) => !d.online)

  const handlePickedInput = (e: React.ChangeEvent<HTMLInputElement>) => {
    const files = Array.from(e.target.files ?? [])
    if (files.length && selected) void handleSendFiles(selected.id, files)
    e.target.value = ''
  }

  return (
    <div
      className="glacier-canvas"
      style={{
        height: '100%',
        minHeight: '100vh',
        display: 'flex',
        padding: 12,
        gap: 12,
        position: 'relative',
      }}
    >
      {/* Hidden categorized & universal file inputs */}
      <input ref={fileInputRef} type="file" multiple hidden onChange={handlePickedInput} />
      <input ref={mediaInputRef} type="file" accept="image/*,video/*" multiple hidden onChange={handlePickedInput} />
      <input ref={audioInputRef} type="file" accept="audio/*" multiple hidden onChange={handlePickedInput} />
      <input ref={docInputRef} type="file" accept=".pdf,.md,.markdown,.txt,.json,.csv,.log,.ts,.js,.py,.swift,.rs,.yml,.yaml,.zip" multiple hidden onChange={handlePickedInput} />

      {/* ─── Left Glacier Glass Sidebar ─────────────────────────────── */}
      <aside
        className={`water-droplet ${mobileRailOpen ? 'flex' : 'hidden md:flex'}`}
        style={{
          width: 288,
          flexShrink: 0,
          borderRadius: 26,
          padding: '16px 14px',
          flexDirection: 'column',
          gap: 11,
          minHeight: 0,
          zIndex: 30,
        }}
      >
        {/* Brand + Quick Utility Icons */}
        <div className="flex items-center justify-between gap-2" style={{ padding: '2px 4px' }}>
          <MeshDropLockup size={24} />
          <div className="flex items-center gap-1.5">
            <IconBtn
              size={32}
              title={`${t('settings.appearance.theme')}: ${t(`app.theme.${themeMode}`)}`}
              onClick={cycleTheme}
            >
              {actualTheme === 'dark' ? (
                <svg width="15" height="15" viewBox="0 0 24 24" fill="none" aria-hidden="true">
                  <path d="M21 12.8A9 9 0 1 1 11.2 3a7 7 0 0 0 9.8 9.8Z" stroke="currentColor" strokeWidth="1.8" strokeLinejoin="round" />
                </svg>
              ) : (
                <svg width="15" height="15" viewBox="0 0 24 24" fill="none" aria-hidden="true">
                  <circle cx="12" cy="12" r="4.2" stroke="currentColor" strokeWidth="1.8" />
                  <path d="M12 2.5v2.2M12 19.3v2.2M4.7 4.7l1.6 1.6M17.7 17.7l1.6 1.6M2.5 12h2.2M19.3 12h2.2M4.7 19.3l1.6-1.6M17.7 6.3l1.6-1.6" stroke="currentColor" strokeWidth="1.8" strokeLinecap="round" />
                </svg>
              )}
            </IconBtn>
            <IconBtn
              size={32}
              active={view === 'settings'}
              title={t('workspace.settings')}
              onClick={() => {
                setView(view === 'settings' ? 'chat' : 'settings')
                setMobileRailOpen(false)
              }}
            >
              <svg width="15" height="15" viewBox="0 0 24 24" fill="none" aria-hidden="true">
                <circle cx="12" cy="12" r="3.2" stroke="currentColor" strokeWidth="1.8" />
                <path d="M19.4 15a1.7 1.7 0 0 0 .3 1.8l.1.1a2 2 0 1 1-2.8 2.8l-.1-.1a1.7 1.7 0 0 0-1.8-.3 1.7 1.7 0 0 0-1 1.5V21a2 2 0 1 1-4 0v-.2a1.7 1.7 0 0 0-1-1.5 1.7 1.7 0 0 0-1.8.3l-.1.1a2 2 0 1 1-2.8-2.8l.1-.1a1.7 1.7 0 0 0 .3-1.8 1.7 1.7 0 0 0-1.5-1H3a2 2 0 1 1 0-4h.2a1.7 1.7 0 0 0 1.5-1 1.7 1.7 0 0 0-.3-1.8l-.1-.1a2 2 0 1 1 2.8-2.8l.1.1a1.7 1.7 0 0 0 1.8.3h.1a1.7 1.7 0 0 0 1-1.5V3a2 2 0 1 1 4 0v.2a1.7 1.7 0 0 0 1 1.5 1.7 1.7 0 0 0 1.8-.3l.1-.1a2 2 0 1 1 2.8 2.8l-.1.1a1.7 1.7 0 0 0-.3 1.8v.1a1.7 1.7 0 0 0 1.5 1H21a2 2 0 1 1 0 4h-.2a1.7 1.7 0 0 0-1.4 1Z" stroke="currentColor" strokeWidth="1.6" />
              </svg>
            </IconBtn>
          </div>
        </div>

        {/* Workspace Mode Pills */}
        <div className="grid grid-cols-3 gap-1.5">
          <button
            type="button"
            onClick={() => {
              setView(view === 'radar' ? 'chat' : 'radar')
              setMobileRailOpen(false)
            }}
            className={view === 'radar' ? 'droplet-primary' : 'droplet-pill'}
            style={{
              padding: '7px 8px',
              borderRadius: 9999,
              fontSize: 11.5,
              fontWeight: 600,
              color: view === 'radar' ? '#ffffff' : 'var(--text-mute)',
              textAlign: 'center',
            }}
          >
            {t('workspace.radar')}
          </button>
          <button
            type="button"
            onClick={() => {
              setView(view === 'clipboard' ? 'chat' : 'clipboard')
              setMobileRailOpen(false)
            }}
            className={view === 'clipboard' ? 'droplet-primary' : 'droplet-pill'}
            style={{
              padding: '7px 8px',
              borderRadius: 9999,
              fontSize: 11.5,
              fontWeight: 600,
              color: view === 'clipboard' ? '#ffffff' : 'var(--text-mute)',
              textAlign: 'center',
            }}
          >
            {t('workspace.clipboard')}
          </button>
          <button
            type="button"
            onClick={() => {
              setView(view === 'transfers' ? 'chat' : 'transfers')
              setMobileRailOpen(false)
            }}
            className={view === 'transfers' ? 'droplet-primary' : 'droplet-pill'}
            style={{
              padding: '7px 8px',
              borderRadius: 9999,
              fontSize: 11.5,
              fontWeight: 600,
              color: view === 'transfers' ? '#ffffff' : 'var(--text-mute)',
              display: 'inline-flex',
              alignItems: 'center',
              justifyContent: 'center',
              gap: 4,
            }}
          >
            <span className="truncate">{t('app.nav.transfer')}</span>
            {activeTransfers.length > 0 && (
              <span
                style={{
                  minWidth: 16,
                  height: 16,
                  padding: '0 4px',
                  borderRadius: 9999,
                  background: view === 'transfers' ? 'rgba(255,255,255,0.28)' : 'var(--accent)',
                  color: '#ffffff',
                  fontSize: 10,
                  fontWeight: 700,
                  display: 'inline-flex',
                  alignItems: 'center',
                  justifyContent: 'center',
                }}
              >
                {activeTransfers.length}
              </span>
            )}
          </button>
        </div>

        {/* Devices Rail Header + Quick `+ VPN / IP` Trigger */}
        <div className="flex items-center justify-between gap-2" style={{ padding: '2px 4px 0' }}>
          <span style={{ fontSize: 11.5, fontWeight: 600, color: 'var(--text-faint)' }}>
            {t('workspace.devices')} · {onlineDevices.length}
          </span>
          <button
            type="button"
            onClick={() => {
              setVpnError(undefined)
              setVpnModalOpen(true)
            }}
            className="droplet-pill"
            style={{
              padding: '3px 9px',
              fontSize: 10.5,
              fontWeight: 700,
              color: 'var(--sky)',
              fontFamily: '"Geist Mono", monospace',
            }}
          >
            + VPN / IP
          </button>
        </div>

        {/* Live & Recent Devices List */}
        <div className="scroll-thin" style={{ flex: 1, overflowY: 'auto', display: 'flex', flexDirection: 'column', gap: 4 }}>
          {devices.length === 0 && (
            <div style={{ padding: '24px 12px', textAlign: 'center', color: 'var(--text-faint)', fontSize: 12.5 }}>
              {t('common.noOnlineDevices')}
            </div>
          )}

          {[...onlineDevices, ...offlineDevices].map((d) => {
            const peerActiveCount = activeTransfers.filter((tr) => transferMatchesPeer(tr, d)).length
            return (
              <PeerRow
                key={d.id}
                device={d}
                selected={view === 'chat' && selected?.id === d.id}
                dragOver={dragOverPeer === d.id}
                badgeCount={peerActiveCount}
                onSelect={() => {
                  selectPeer(d.id)
                  setView('chat')
                  setMobileRailOpen(false)
                }}
                onDragOver={(over) => setDragOverPeer(over ? d.id : undefined)}
                onDrop={(e) => {
                  setDragOverPeer(undefined)
                  const files = Array.from(e.dataTransfer?.files ?? [])
                  if (files.length) {
                    void handleSendFiles(d.id, files)
                  } else {
                    selectPeer(d.id)
                    setView('chat')
                  }
                }}
              />
            )
          })}
        </div>

        {/* Compact Active Transfer Strip in Sidebar */}
        {activeTransfers.length > 0 && (
          <button
            type="button"
            onClick={() => setView('transfers')}
            className="droplet-pill"
            style={{
              padding: '9px 13px',
              borderRadius: 16,
              display: 'flex',
              flexDirection: 'column',
              gap: 6,
              textAlign: 'left',
            }}
          >
            <div className="flex items-center justify-between gap-2" style={{ width: '100%', fontSize: 11.5 }}>
              <span className="truncate" style={{ fontWeight: 600, color: 'var(--text)' }}>
                {activeTransfers[0].name}
              </span>
              <span style={{ fontFamily: '"Geist Mono", monospace', color: 'var(--accent)', fontWeight: 600 }}>
                {activeTransfers[0].progress}%
              </span>
            </div>
            <ProgressBar value={activeTransfers[0].progress} state={activeTransfers[0].state} height={4} />
          </button>
        )}

        {/* Quiet Gateway Status Pill */}
        <button
          type="button"
          onClick={() => setView('settings')}
          className="droplet-pill"
          style={{
            padding: '8px 12px',
            display: 'flex',
            alignItems: 'center',
            gap: 8,
            fontSize: 11.5,
            color: 'var(--text-mute)',
            textAlign: 'left',
          }}
        >
          <span
            aria-hidden
            style={{
              width: 7,
              height: 7,
              borderRadius: '50%',
              background: mode === 'mock' || conn === 'open' ? 'var(--online)' : 'var(--error)',
              boxShadow: mode === 'mock' || conn === 'open' ? '0 0 0 3px var(--emerald-fill)' : 'none',
              flexShrink: 0,
            }}
          />
          <span className="truncate" style={{ flex: 1, fontWeight: 500 }}>
            {me.name}
          </span>
          {me.hostIp && me.hostIp !== '—' && (
            <span style={{ fontFamily: '"Geist Mono", monospace', fontSize: 10.5, color: 'var(--text-faint)' }}>
              {me.hostIp}
            </span>
          )}
        </button>
      </aside>

      {/* ─── Right Main Workspace Surface ───────────────────────────── */}
      <section
        className="water-droplet"
        onDragEnter={onPaneDragEnter}
        onDragOver={onPaneDragOver}
        onDragLeave={onPaneDragLeave}
        onDrop={onPaneDrop}
        style={{
          flex: 1,
          minWidth: 0,
          borderRadius: 26,
          display: 'flex',
          flexDirection: 'column',
          position: 'relative',
          overflow: 'hidden',
        }}
      >
        {/* Full-pane Translucent Water-Droplet Drop Overlay */}
        {paneDragActive && (
          <div
            style={{
              position: 'absolute',
              inset: 12,
              zIndex: 35,
              borderRadius: 22,
              border: '2px dashed var(--accent)',
              background: 'var(--surface-strong)',
              backdropFilter: 'blur(24px) saturate(190%)',
              WebkitBackdropFilter: 'blur(24px) saturate(190%)',
              display: 'flex',
              flexDirection: 'column',
              alignItems: 'center',
              justifyContent: 'center',
              gap: 10,
              pointerEvents: 'none',
            }}
          >
            <div
              className="droplet-primary"
              style={{
                width: 54,
                height: 54,
                borderRadius: '50%',
                display: 'flex',
                alignItems: 'center',
                justifyContent: 'center',
              }}
            >
              <svg width="24" height="24" viewBox="0 0 24 24" fill="none" aria-hidden="true">
                <path d="M12 16V4m0 0-4.5 4.5M12 4l4.5 4.5" stroke="currentColor" strokeWidth="2.2" strokeLinecap="round" strokeLinejoin="round" />
                <path d="M4 16.5v1.5A2 2 0 0 0 6 20h12a2 2 0 0 0 2-2v-1.5" stroke="currentColor" strokeWidth="2.2" strokeLinecap="round" />
              </svg>
            </div>
            <div className="font-display" style={{ fontSize: 22, fontWeight: 700, color: 'var(--text)' }}>
              {selected
                ? t('workspace.dropToPeer', { who: selected.who })
                : t('workspace.dropAnywhere')}
            </div>
          </div>
        )}

        {/* Mobile header bar when rail is collapsed */}
        <div
          className="flex md:hidden items-center justify-between gap-2"
          style={{ padding: '10px 14px', borderBottom: '1px solid var(--border)' }}
        >
          <button
            type="button"
            onClick={() => setMobileRailOpen((o) => !o)}
            className="droplet-pill"
            style={{ padding: '6px 12px', fontSize: 12, fontWeight: 600 }}
          >
            ☰ {t('workspace.devices')}
          </button>
          {view !== 'chat' && (
            <button
              type="button"
              onClick={() => setView('chat')}
              className="droplet-pill"
              style={{ padding: '6px 12px', fontSize: 12, fontWeight: 600 }}
            >
              {t('app.nav.chat')}
            </button>
          )}
        </div>

        {/* ── View 1: Peer Multimedia Conversation Stream ── */}
        {view === 'chat' && selected ? (
          <>
            <header
              className="flex items-center justify-between gap-3"
              style={{
                padding: '14px 20px',
                borderBottom: '1px solid var(--border)',
                flexShrink: 0,
              }}
            >
              <div className="flex items-center gap-3 min-w-0">
                <Avatar
                  initials={selected.initials}
                  color={selected.color}
                  size={38}
                  ring={selected.online ? 'online' : 'none'}
                />
                <div className="min-w-0">
                  <div className="flex items-center gap-2">
                    <span className="font-display truncate" style={{ fontSize: 16, fontWeight: 700, letterSpacing: '-0.015em' }}>
                      {selected.who}
                    </span>
                    {selected.isVpn && (
                      <span
                        style={{
                          fontSize: 10,
                          fontWeight: 700,
                          fontFamily: '"Geist Mono", monospace',
                          color: 'var(--sky)',
                          background: 'var(--sky-fill)',
                          border: '1px solid rgba(99, 102, 241, 0.24)',
                          padding: '1px 6px',
                          borderRadius: 9999,
                        }}
                      >
                        VPN
                      </span>
                    )}
                    <span
                      style={{
                        width: 7,
                        height: 7,
                        borderRadius: '50%',
                        background: selected.online ? 'var(--online)' : 'var(--ink-30)',
                      }}
                    />
                  </div>
                  <div
                    className="flex items-center gap-1.5 truncate"
                    style={{ fontSize: 11.5, color: 'var(--text-faint)' }}
                  >
                    <KindGlyph kind={selected.kind} size={9.5} />
                    <span className="truncate">{selected.endpoint ?? selected.name}</span>
                    {selected.online && selected.rtt > 0 && (
                      <>
                        <span>·</span>
                        <span style={{ fontFamily: '"Geist Mono", monospace' }}>{selected.rtt} ms</span>
                      </>
                    )}
                  </div>
                </div>
              </div>

              <div className="flex items-center gap-2 flex-shrink-0">
                <button
                  type="button"
                  onClick={() => void handleQuickPushClipboard()}
                  className="droplet-pill"
                  style={{ padding: '7px 13px', fontSize: 12, fontWeight: 600, color: 'var(--text-mute)' }}
                >
                  {t('workspace.pushClipboard')}
                </button>
                <button
                  type="button"
                  onClick={() => fileInputRef.current?.click()}
                  className="droplet-primary"
                  style={{ padding: '7px 15px', borderRadius: 9999, fontSize: 12, fontWeight: 600 }}
                >
                  + {t('dropZone.chooseFiles')}
                </button>
              </div>
            </header>

            {/* Stream */}
            <div
              className="scroll-thin"
              style={{
                flex: 1,
                overflowY: 'auto',
                padding: '20px 22px',
                display: 'flex',
                flexDirection: 'column',
                gap: 14,
                minHeight: 0,
              }}
            >
              {peerStream.length === 0 ? (
                <div
                  style={{
                    margin: 'auto',
                    textAlign: 'center',
                    maxWidth: 360,
                    display: 'flex',
                    flexDirection: 'column',
                    alignItems: 'center',
                    gap: 12,
                    color: 'var(--text-mute)',
                  }}
                >
                  <p style={{ margin: 0, fontSize: 13.5 }}>{t('workspace.emptyStream')}</p>
                  <button
                    type="button"
                    onClick={() => fileInputRef.current?.click()}
                    className="droplet-primary"
                    style={{ padding: '9px 18px', borderRadius: 9999, fontSize: 13, fontWeight: 600 }}
                  >
                    {t('dropZone.chooseFiles')}
                  </button>
                </div>
              ) : (
                peerStream.map((entry) => {
                  const liveTr = transfers.find((tr) => tr.id === entry.id)
                  const mine = entry.dir === 'outgoing'
                  return (
                    <div
                      key={entry.id}
                      style={{
                        display: 'flex',
                        justifyContent: mine ? 'flex-end' : 'flex-start',
                      }}
                    >
                      <MediaDocumentPreview
                        entry={entry}
                        mode={mode}
                        transfer={liveTr}
                        onCancel={() => { void cancelTransfer(entry.id) }}
                        onRetry={mine ? () => { void retryTransfer(entry.id) } : undefined}
                        onDelete={() => { void deleteHistoryItem(entry.id) }}
                      />
                    </div>
                  )
                })
              )}
              <div ref={streamEndRef} />
            </div>

            {/* Subtle Non-blocking Status Pill */}
            {statusNote && (
              <div
                role="status"
                style={{
                  alignSelf: 'center',
                  marginBottom: 6,
                  padding: '5px 14px',
                  borderRadius: 9999,
                  background: 'var(--surface-strong)',
                  border: '1px solid var(--glass-border)',
                  boxShadow: 'var(--shadow-droplet)',
                  fontSize: 12,
                  fontWeight: 600,
                  color: 'var(--accent)',
                }}
              >
                {statusNote}
              </div>
            )}

            {/* Composer Capsule: Attach Popover + Emoji + Voice Recording + Paste/Text */}
            <div style={{ padding: '10px 16px 14px', flexShrink: 0 }}>
              {recordingVoice ? (
                <VoiceRecorderBar
                  mode={mode}
                  onCancel={() => setRecordingVoice(false)}
                  onError={(msg) => flashNote(msg)}
                  onFinishVoice={(voiceFile) => {
                    setRecordingVoice(false)
                    if (selected) void handleSendFiles(selected.id, [voiceFile])
                  }}
                />
              ) : (
                <div
                  className="droplet-pill"
                  style={{
                    display: 'flex',
                    alignItems: 'flex-end',
                    gap: 6,
                    padding: '6px 8px 6px 8px',
                    borderRadius: 24,
                  }}
                >
                  {/* Categorized Media & Document Attach Popover */}
                  <button
                    type="button"
                    title={t('workspace.attachFiles')}
                    aria-label={t('workspace.attachFiles')}
                    {...({ popovertarget: attachPopoverId } as Record<string, string>)}
                    className="droplet-pill"
                    style={{
                      minWidth: 34,
                      minHeight: 34,
                      width: 34,
                      height: 34,
                      borderRadius: 9999,
                      display: 'inline-flex',
                      alignItems: 'center',
                      justifyContent: 'center',
                      color: 'var(--text-mute)',
                    }}
                  >
                    <svg width="16" height="16" viewBox="0 0 24 24" fill="none" aria-hidden="true">
                      <path d="M12 5v14M5 12h14" stroke="currentColor" strokeWidth="2" strokeLinecap="round" />
                    </svg>
                  </button>

                  <div
                    ref={attachPanelRef}
                    id={attachPopoverId}
                    {...({ popover: 'auto' } as Record<string, string>)}
                    className="composer-popover"
                    style={{ width: 214 }}
                  >
                    <div style={{ padding: 6, display: 'flex', flexDirection: 'column', gap: 2 }}>
                      <button
                        type="button"
                        onClick={() => { closeAttachPopover(); mediaInputRef.current?.click() }}
                        style={{ padding: '8px 12px', borderRadius: 14, fontSize: 12.5, fontWeight: 600, textAlign: 'left', display: 'flex', alignItems: 'center', gap: 8 }}
                      >
                        <span aria-hidden="true">🎬</span>
                        <span>{t('composer.attachPhotoVideo')}</span>
                      </button>
                      <button
                        type="button"
                        onClick={() => { closeAttachPopover(); audioInputRef.current?.click() }}
                        style={{ padding: '8px 12px', borderRadius: 14, fontSize: 12.5, fontWeight: 600, textAlign: 'left', display: 'flex', alignItems: 'center', gap: 8 }}
                      >
                        <span aria-hidden="true">🎵</span>
                        <span>{t('composer.attachAudio')}</span>
                      </button>
                      <button
                        type="button"
                        onClick={() => { closeAttachPopover(); docInputRef.current?.click() }}
                        style={{ padding: '8px 12px', borderRadius: 14, fontSize: 12.5, fontWeight: 600, textAlign: 'left', display: 'flex', alignItems: 'center', gap: 8 }}
                      >
                        <span aria-hidden="true">📄</span>
                        <span>{t('composer.attachDocs')}</span>
                      </button>
                      <button
                        type="button"
                        onClick={() => { closeAttachPopover(); fileInputRef.current?.click() }}
                        style={{ padding: '8px 12px', borderRadius: 14, fontSize: 12.5, fontWeight: 600, textAlign: 'left', display: 'flex', alignItems: 'center', gap: 8 }}
                      >
                        <span aria-hidden="true">📁</span>
                        <span>{t('composer.attachAny')}</span>
                      </button>
                    </div>
                  </div>

                  {/* Emoji Picker Popover */}
                  <EmojiPickerPopover onSelect={handleInsertEmoji} />

                  {/* Auto-growing Textarea */}
                  <textarea
                    ref={textareaRef}
                    value={draft}
                    onChange={(e) => setDraft(e.target.value)}
                    onKeyDown={(e) => {
                      if (e.key === 'Enter' && !e.shiftKey) {
                        e.preventDefault()
                        void handleSendDraft()
                      }
                    }}
                    onPaste={(e) => {
                      const pastedFiles = Array.from(e.clipboardData?.files ?? [])
                      if (pastedFiles.length > 0 && selected) {
                        e.preventDefault()
                        void handleSendFiles(selected.id, pastedFiles)
                      }
                    }}
                    placeholder={t('chat.composerPlaceholder')}
                    rows={1}
                    style={{
                      flex: 1,
                      minHeight: 34,
                      maxHeight: 128,
                      padding: '7px 4px',
                      background: 'transparent',
                      border: 'none',
                      outline: 'none',
                      resize: 'none',
                      color: 'var(--text)',
                      fontSize: 13.5,
                      lineHeight: 1.45,
                    }}
                  />

                  {/* Voice Recording Microphone Trigger */}
                  <IconBtn
                    size={34}
                    title={t('composer.recordVoice')}
                    onClick={() => setRecordingVoice(true)}
                  >
                    <svg width="16" height="16" viewBox="0 0 24 24" fill="none" aria-hidden="true">
                      <rect x="9" y="3" width="6" height="11" rx="3" stroke="currentColor" strokeWidth="1.8" />
                      <path d="M5.5 11a6.5 6.5 0 0 0 13 0M12 17.5V21m-3.5 0h7" stroke="currentColor" strokeWidth="1.8" strokeLinecap="round" />
                    </svg>
                  </IconBtn>

                  {/* Send Button */}
                  <button
                    type="button"
                    onClick={() => { void handleSendDraft() }}
                    disabled={!draft.trim() || sending}
                    className={draft.trim() ? 'droplet-primary' : 'droplet-pill'}
                    style={{
                      minHeight: 34,
                      padding: '0 16px',
                      borderRadius: 9999,
                      fontSize: 12.5,
                      fontWeight: 600,
                      color: draft.trim() ? '#ffffff' : 'var(--text-faint)',
                      opacity: !draft.trim() || sending ? 0.55 : 1,
                      cursor: !draft.trim() || sending ? 'default' : 'pointer',
                    }}
                  >
                    {sending ? '…' : t('common.send')}
                  </button>
                </div>
              )}
            </div>
          </>
        ) : view === 'radar' || (view === 'chat' && !selected) ? (
          /* ── View 2: Interactive Glacier Radar Overview ── */
          <div
            className="scroll-thin"
            style={{
              flex: 1,
              overflowY: 'auto',
              padding: '24px',
              display: 'flex',
              flexDirection: 'column',
              alignItems: 'center',
              justifyContent: 'center',
              gap: 20,
            }}
          >
            <Radar
              devices={devices}
              size={360}
              selectedId={selected?.id}
              meIp={me.ip}
              meName={me.name}
              onSelectPeer={(id) => {
                selectPeer(id)
                setView('chat')
              }}
              onDropFiles={(id, files) => {
                void handleSendFiles(id, files)
              }}
            />

            <div style={{ textAlign: 'center', display: 'flex', flexDirection: 'column', alignItems: 'center', gap: 12 }}>
              <p style={{ margin: 0, fontSize: 13, color: 'var(--text-mute)' }}>
                {t('workspace.radarHint')}
              </p>
              <div className="flex items-center gap-2.5 flex-wrap justify-center">
                {selected && (
                  <button
                    type="button"
                    onClick={() => fileInputRef.current?.click()}
                    className="droplet-primary"
                    style={{ padding: '9px 20px', borderRadius: 9999, fontSize: 13, fontWeight: 600 }}
                  >
                    {t('dropZone.chooseFiles')}
                  </button>
                )}
                <button
                  type="button"
                  onClick={() => {
                    setVpnError(undefined)
                    setVpnModalOpen(true)
                  }}
                  className="droplet-pill"
                  style={{ padding: '9px 16px', fontSize: 13, fontWeight: 600, color: 'var(--sky)' }}
                >
                  + {t('vpn.addTitle')}
                </button>
                {selected && (
                  <button
                    type="button"
                    onClick={() => setView('chat')}
                    className="droplet-pill"
                    style={{ padding: '9px 18px', fontSize: 13, fontWeight: 600, color: 'var(--text)' }}
                  >
                    {selected.who} →
                  </button>
                )}
              </div>
            </div>
          </div>
        ) : view === 'clipboard' ? (
          <ClipboardPage embedded />
        ) : view === 'transfers' ? (
          <TransferPage embedded />
        ) : (
          <SettingsPage embedded />
        )}
      </section>

      {/* ─── Quick-Connect VPN / Direct IP Modal (<dialog>) ─────────── */}
      <Modal
        open={vpnModalOpen}
        title={t('vpn.addTitle')}
        onClose={() => setVpnModalOpen(false)}
        maxWidth={460}
      >
        <form
          onSubmit={(e) => {
            e.preventDefault()
            void handleSubmitVpnModal()
          }}
          style={{ display: 'flex', flexDirection: 'column', gap: 12 }}
        >
          <div className="flex items-center gap-2">
            <input
              value={vpnInput}
              onChange={(e) => {
                setVpnInput(e.target.value)
                setVpnError(undefined)
              }}
              placeholder={t('vpn.placeholder')}
              spellCheck={false}
              autoFocus
              style={{
                flex: 1,
                minWidth: 0,
                padding: '10px 14px',
                borderRadius: 14,
                background: 'var(--surface)',
                border: `1px solid ${vpnError ? 'var(--error)' : 'var(--border)'}`,
                color: 'var(--text)',
                fontFamily: '"Geist Mono", monospace',
                fontSize: 13,
              }}
            />
            <button
              type="submit"
              disabled={!vpnInput.trim() || vpnBusy}
              className="droplet-primary"
              style={{
                padding: '10px 18px',
                borderRadius: 9999,
                fontSize: 13,
                fontWeight: 600,
                opacity: !vpnInput.trim() || vpnBusy ? 0.45 : 1,
              }}
            >
              {t('vpn.connectBtn')}
            </button>
          </div>

          {vpnError && (
            <div role="alert" style={{ fontSize: 12, color: 'var(--error)' }}>
              {vpnError}
            </div>
          )}

          {vpnStatus.peers.length > 0 && (
            <div style={{ display: 'flex', flexDirection: 'column', gap: 6, marginTop: 4 }}>
              <div style={{ fontSize: 11.5, fontWeight: 600, color: 'var(--text-faint)' }}>
                {t('vpn.savedEndpoints')}
              </div>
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
            </div>
          )}
        </form>
      </Modal>
    </div>
  )
}
