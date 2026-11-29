import { useEffect, useRef, useState } from 'react'
import { useTranslation } from 'react-i18next'

function pickRecorderMime(): { mime: string; ext: string } {
  if (typeof MediaRecorder === 'undefined') return { mime: 'audio/wav', ext: 'wav' }
  const candidates: Array<{ mime: string; ext: string }> = [
    { mime: 'audio/webm;codecs=opus', ext: 'webm' },
    { mime: 'audio/webm', ext: 'webm' },
    { mime: 'audio/mp4', ext: 'm4a' },
    { mime: 'audio/ogg;codecs=opus', ext: 'ogg' },
  ]
  for (const c of candidates) {
    try {
      if (MediaRecorder.isTypeSupported(c.mime)) return c
    } catch {
      /* ignore */
    }
  }
  return { mime: '', ext: 'webm' }
}

function buildSimulatedVoiceWavFile(durationSec: number): File {
  const sampleRate = 22050
  const secs = Math.max(1.2, Math.min(8, durationSec || 2))
  const numSamples = Math.floor(sampleRate * secs)
  const buf = new ArrayBuffer(44 + numSamples * 2)
  const view = new DataView(buf)
  const writeStr = (off: number, s: string) => {
    for (let i = 0; i < s.length; i++) view.setUint8(off + i, s.charCodeAt(i))
  }
  writeStr(0, 'RIFF')
  view.setUint32(4, 36 + numSamples * 2, true)
  writeStr(8, 'WAVE')
  writeStr(12, 'fmt ')
  view.setUint32(16, 16, true)
  view.setUint16(20, 1, true)
  view.setUint16(22, 1, true)
  view.setUint32(24, sampleRate, true)
  view.setUint32(28, sampleRate * 2, true)
  view.setUint16(32, 2, true)
  view.setUint16(34, 16, true)
  writeStr(36, 'data')
  view.setUint32(40, numSamples * 2, true)
  for (let i = 0; i < numSamples; i++) {
    const t = i / sampleRate
    const freq = 440 + 110 * Math.sin(t * 3.5)
    const env = Math.min(1, t * 20) * Math.min(1, (secs - t) * 8) * 0.26
    const val = Math.sin(2 * Math.PI * freq * t) * env
    view.setInt16(44 + i * 2, Math.max(-32767, Math.min(32767, val * 32767)), true)
  }
  const stamp = new Date().toISOString().replace(/[:.]/g, '-').slice(11, 19)
  return new File([buf], `voice-${stamp}.wav`, { type: 'audio/wav' })
}

function formatRecTimer(sec: number): string {
  const m = Math.floor(sec / 60)
  const s = sec % 60
  return `${String(m).padStart(2, '0')}:${String(s).padStart(2, '0')}`
}

interface Props {
  mode: 'live' | 'mock'
  onFinishVoice: (file: File) => void
  onCancel: () => void
  onError: (msg: string) => void
}

export function VoiceRecorderBar({ mode, onFinishVoice, onCancel, onError }: Props) {
  const { t } = useTranslation()
  const [elapsed, setElapsed] = useState(0)
  const startMsRef = useRef(Date.now())
  const streamRef = useRef<MediaStream | null>(null)
  const recorderRef = useRef<MediaRecorder | null>(null)
  const chunksRef = useRef<BlobPart[]>([])
  const mimeInfoRef = useRef<{ mime: string; ext: string }>({ mime: 'audio/webm', ext: 'webm' })
  const simulatedRef = useRef(false)
  const actionRef = useRef<'none' | 'send' | 'cancel'>('none')

  const stopTracks = () => {
    streamRef.current?.getTracks().forEach((tr) => tr.stop())
    streamRef.current = null
  }

  useEffect(() => {
    let active = true
    startMsRef.current = Date.now()
    const tick = window.setInterval(() => {
      setElapsed(Math.floor((Date.now() - startMsRef.current) / 1000))
    }, 250)

    const startRecording = async () => {
      if (typeof navigator === 'undefined' || !navigator.mediaDevices?.getUserMedia || typeof MediaRecorder === 'undefined') {
        if (mode === 'mock') {
          simulatedRef.current = true
          return
        }
        onError(t('composer.micDenied'))
        onCancel()
        return
      }
      try {
        const stream = await navigator.mediaDevices.getUserMedia({ audio: true })
        if (!active) {
          stream.getTracks().forEach((tr) => tr.stop())
          return
        }
        streamRef.current = stream
        const chosen = pickRecorderMime()
        mimeInfoRef.current = chosen
        const rec = chosen.mime ? new MediaRecorder(stream, { mimeType: chosen.mime }) : new MediaRecorder(stream)
        chunksRef.current = []
        rec.ondataavailable = (ev) => {
          if (ev.data && ev.data.size > 0) chunksRef.current.push(ev.data)
        }
        rec.onstop = () => {
          stopTracks()
          if (actionRef.current !== 'send') return
          const actualMime = rec.mimeType || chosen.mime || 'audio/webm'
          const ext = actualMime.includes('mp4') ? 'm4a' : actualMime.includes('ogg') ? 'ogg' : 'webm'
          const blob = new Blob(chunksRef.current, { type: actualMime })
          const stamp = new Date().toISOString().replace(/[:.]/g, '-').slice(11, 19)
          const file = new File([blob], `voice-${stamp}.${ext}`, { type: actualMime })
          onFinishVoice(file)
        }
        recorderRef.current = rec
        rec.start(200)
      } catch {
        if (!active) return
        if (mode === 'mock') {
          simulatedRef.current = true
        } else {
          onError(t('composer.micDenied'))
          onCancel()
        }
      }
    }

    void startRecording()

    return () => {
      active = false
      window.clearInterval(tick)
      if (recorderRef.current && recorderRef.current.state !== 'inactive') {
        actionRef.current = 'cancel'
        try { recorderRef.current.stop() } catch { /* ignore */ }
      }
      stopTracks()
    }
  }, [])

  const handleCancel = () => {
    actionRef.current = 'cancel'
    if (recorderRef.current && recorderRef.current.state !== 'inactive') {
      try { recorderRef.current.stop() } catch { /* ignore */ }
    }
    stopTracks()
    onCancel()
  }

  const handleSend = () => {
    actionRef.current = 'send'
    const dur = Math.max(1, (Date.now() - startMsRef.current) / 1000)
    if (simulatedRef.current || !recorderRef.current) {
      stopTracks()
      onFinishVoice(buildSimulatedVoiceWavFile(dur))
      return
    }
    if (recorderRef.current.state !== 'inactive') {
      recorderRef.current.stop()
    } else {
      stopTracks()
      onCancel()
    }
  }

  return (
    <div
      className="droplet-pill flex items-center justify-between gap-3"
      style={{
        padding: '6px 8px 6px 14px',
        borderRadius: 24,
        borderColor: 'rgba(220, 38, 38, 0.35)',
      }}
    >
      <div className="flex items-center gap-2.5 min-w-0">
        <span
          aria-hidden="true"
          style={{
            width: 9,
            height: 9,
            borderRadius: '50%',
            background: 'var(--error)',
            boxShadow: '0 0 0 4px rgba(220, 38, 38, 0.18)',
            animation: 'pulseHalo 1.5s ease-out infinite',
            flexShrink: 0,
          }}
        />
        <span style={{ fontFamily: '"Geist Mono", monospace', fontSize: 13, fontWeight: 700, color: 'var(--text)' }}>
          {formatRecTimer(elapsed)}
        </span>
        <span className="truncate" style={{ fontSize: 12.5, color: 'var(--text-mute)' }}>
          {t('composer.recordingVoice')}
        </span>
      </div>

      <div className="flex items-center gap-2 flex-shrink-0">
        <button
          type="button"
          onClick={handleCancel}
          className="droplet-pill"
          style={{
            minHeight: 32,
            padding: '0 13px',
            fontSize: 12,
            fontWeight: 600,
            color: 'var(--text-mute)',
          }}
        >
          {t('common.cancel')}
        </button>
        <button
          type="button"
          onClick={handleSend}
          className="droplet-primary"
          style={{
            minHeight: 32,
            padding: '0 16px',
            borderRadius: 9999,
            fontSize: 12.5,
            fontWeight: 600,
          }}
        >
          {t('composer.sendVoice')}
        </button>
      </div>
    </div>
  )
}
