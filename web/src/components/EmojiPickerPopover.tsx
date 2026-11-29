import { useId, useRef, useState } from 'react'
import { useTranslation } from 'react-i18next'

const RECENT_STORAGE_KEY = 'meshdrop.recentEmojis'

const DEFAULT_RECENT = ['👍', '🎉', '✨', '🔥', '❤️', '😂', '🙏', '🚀', '✅', '👀', '💡', '📎']

const CATEGORIES = [
  {
    id: 'recent',
    icon: '🕒',
    emojis: [] as string[],
  },
  {
    id: 'smileys',
    icon: '😊',
    emojis: [
      '😀', '😄', '😁', '😆', '😅', '😂', '🤣', '😊', '😇', '🙂', '😉', '😌',
      '😍', '🥰', '😘', '😋', '😎', '🤓', '🧐', '🤔', '🫡', '🤗', '🥳', '😴',
      '😮', '😲', '😳', '🥺', '😢', '😭', '😤', '🤯',
    ],
  },
  {
    id: 'gestures',
    icon: '👋',
    emojis: [
      '👍', '👎', '👌', '🤌', '✌️', '🤞', '🤟', '🤘', '👏', '🙌', '👐', '🤝',
      '🙏', '✍️', '💪', '👋', '🤚', '🖐️', '👆', '👇', '👈', '👉', '🫡', '🫶',
    ],
  },
  {
    id: 'objects',
    icon: '💻',
    emojis: [
      '💻', '📱', '⌚', '🖥️', '⌨️', '📷', '🎥', '🎙️', '🎧', '🔋', '📡', '🛰️',
      '📁', '📄', '📊', '📎', '🔒', '🔑', '🚀', '⚡', '🌊', '❄️', '💧', '🧊',
    ],
  },
  {
    id: 'symbols',
    icon: '✨',
    emojis: [
      '✅', '☑️', '✔️', '❌', '⚠️', '❗', '❓', '💡', '🔥', '✨', '🌟', '💫',
      '❤️', '🩵', '💙', '💚', '🎯', '📌', '🔗', '🔄', '➡️', '⬅️', '⬆️', '⬇️',
    ],
  },
] as const

type CategoryId = (typeof CATEGORIES)[number]['id']

function loadRecentEmojis(): string[] {
  if (typeof localStorage === 'undefined') return DEFAULT_RECENT
  try {
    const raw = localStorage.getItem(RECENT_STORAGE_KEY)
    if (!raw) return DEFAULT_RECENT
    const parsed = JSON.parse(raw)
    if (Array.isArray(parsed) && parsed.length > 0) return parsed.slice(0, 16)
    return DEFAULT_RECENT
  } catch {
    return DEFAULT_RECENT
  }
}

function saveRecentEmoji(emoji: string, current: string[]): string[] {
  const next = [emoji, ...current.filter((e) => e !== emoji)].slice(0, 16)
  try {
    localStorage.setItem(RECENT_STORAGE_KEY, JSON.stringify(next))
  } catch {
    /* ignore */
  }
  return next
}

interface Props {
  onSelect: (emoji: string) => void
  disabled?: boolean
}

export function EmojiPickerPopover({ onSelect, disabled }: Props) {
  const { t } = useTranslation()
  const popoverId = `emoji-pop-${useId().replace(/:/g, '')}`
  const panelRef = useRef<HTMLDivElement>(null)
  const [activeCat, setActiveCat] = useState<CategoryId>('recent')
  const [recent, setRecent] = useState<string[]>(() => loadRecentEmojis())

  const currentList =
    activeCat === 'recent'
      ? recent
      : (CATEGORIES.find((c) => c.id === activeCat)?.emojis ?? [])

  const pick = (emoji: string) => {
    setRecent((prev) => saveRecentEmoji(emoji, prev))
    onSelect(emoji)
    try {
      ;(panelRef.current as (HTMLDivElement & { hidePopover?: () => void }) | null)?.hidePopover?.()
    } catch {
      /* ignore */
    }
  }

  return (
    <>
      <button
        type="button"
        disabled={disabled}
        title={t('composer.emoji')}
        aria-label={t('composer.emoji')}
        {...({ popovertarget: popoverId } as Record<string, string>)}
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
          fontSize: 16,
          opacity: disabled ? 0.45 : 1,
        }}
      >
        <svg width="17" height="17" viewBox="0 0 24 24" fill="none" aria-hidden="true">
          <circle cx="12" cy="12" r="9" stroke="currentColor" strokeWidth="1.8" />
          <path d="M8.5 14.5c.9 1.3 2.1 2 3.5 2s2.6-.7 3.5-2" stroke="currentColor" strokeWidth="1.8" strokeLinecap="round" />
          <circle cx="9" cy="10" r="1.1" fill="currentColor" />
          <circle cx="15" cy="10" r="1.1" fill="currentColor" />
        </svg>
      </button>

      <div
        ref={panelRef}
        id={popoverId}
        {...({ popover: 'auto' } as Record<string, string>)}
        className="composer-popover"
        style={{ width: 292 }}
      >
        <div style={{ padding: 10, display: 'flex', flexDirection: 'column', gap: 8 }}>
          {/* Category tabs */}
          <div className="flex items-center justify-between gap-1" style={{ paddingBottom: 6, borderBottom: '1px solid var(--border)' }}>
            {CATEGORIES.map((cat) => {
              const isSel = activeCat === cat.id
              return (
                <button
                  key={cat.id}
                  type="button"
                  onClick={() => setActiveCat(cat.id)}
                  aria-label={t(`composer.emojiCat.${cat.id}`)}
                  title={t(`composer.emojiCat.${cat.id}`)}
                  style={{
                    flex: 1,
                    height: 30,
                    borderRadius: 9999,
                    background: isSel ? 'var(--lime-fill)' : 'transparent',
                    border: isSel ? '1px solid var(--accent)' : '1px solid transparent',
                    fontSize: 15,
                    display: 'inline-flex',
                    alignItems: 'center',
                    justifyContent: 'center',
                  }}
                >
                  {cat.icon}
                </button>
              )
            })}
          </div>

          <div style={{ fontSize: 11, fontWeight: 600, color: 'var(--text-faint)', padding: '0 4px' }}>
            {t(`composer.emojiCat.${activeCat}`)}
          </div>

          {/* Emoji Grid */}
          <div
            className="scroll-thin"
            style={{
              display: 'grid',
              gridTemplateColumns: 'repeat(8, 1fr)',
              gap: 3,
              maxHeight: 176,
              overflowY: 'auto',
            }}
          >
            {currentList.map((em) => (
              <button
                key={em}
                type="button"
                onClick={() => pick(em)}
                style={{
                  height: 32,
                  borderRadius: 10,
                  fontSize: 18,
                  display: 'inline-flex',
                  alignItems: 'center',
                  justifyContent: 'center',
                }}
              >
                {em}
              </button>
            ))}
          </div>
        </div>
      </div>
    </>
  )
}
