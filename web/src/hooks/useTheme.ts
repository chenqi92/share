import { useEffect, useState } from 'react'

export type ThemeMode = 'light' | 'dark' | 'system'

const STORAGE_KEY = 'meshdrop-theme'

function readUrlTheme(): ThemeMode | null {
  if (typeof window === 'undefined') return null
  const fromUrl = new URLSearchParams(window.location.search).get('theme')
  if (fromUrl === 'light' || fromUrl === 'dark' || fromUrl === 'system') return fromUrl
  return null
}

function readInitial(): ThemeMode {
  const fromUrl = readUrlTheme()
  if (fromUrl) return fromUrl
  if (typeof localStorage === 'undefined') return 'system'
  try {
    const v = localStorage.getItem(STORAGE_KEY)
    return v === 'light' || v === 'dark' ? v : 'system'
  } catch {
    return 'system'
  }
}

function resolveSystem(): 'light' | 'dark' {
  if (typeof window === 'undefined') return 'light'
  return window.matchMedia('(prefers-color-scheme: dark)').matches ? 'dark' : 'light'
}

function syncDomTheme(mode: ThemeMode) {
  if (typeof document === 'undefined') return
  const meta = document.querySelector('meta[name="color-scheme"]') as HTMLMetaElement | null
  if (mode === 'light' || mode === 'dark') {
    document.documentElement.dataset.theme = mode
    if (meta) meta.content = mode
  } else {
    delete document.documentElement.dataset.theme
    if (meta) meta.content = 'light dark'
  }
}

export function useTheme(): { mode: ThemeMode; setMode: (m: ThemeMode) => void; actual: 'light' | 'dark' } {
  const [mode, setModeState] = useState<ThemeMode>(() => readInitial())
  const [systemScheme, setSystemScheme] = useState<'light' | 'dark'>(() => resolveSystem())

  useEffect(() => {
    syncDomTheme(mode)
  }, [mode])

  useEffect(() => {
    if (typeof window === 'undefined') return
    const mq = window.matchMedia('(prefers-color-scheme: dark)')
    const onMqChange = () => setSystemScheme(mq.matches ? 'dark' : 'light')
    const onStorage = (e: StorageEvent) => {
      if (e.key !== STORAGE_KEY || readUrlTheme()) return
      const next: ThemeMode = e.newValue === 'light' || e.newValue === 'dark' ? e.newValue : 'system'
      setModeState(next)
    }
    mq.addEventListener('change', onMqChange)
    window.addEventListener('storage', onStorage)
    return () => {
      mq.removeEventListener('change', onMqChange)
      window.removeEventListener('storage', onStorage)
    }
  }, [])

  const setMode = (m: ThemeMode) => {
    try {
      if (m === 'system') {
        localStorage.removeItem(STORAGE_KEY)
      } else {
        localStorage.setItem(STORAGE_KEY, m)
      }
    } catch {
      /* ignore */
    }
    syncDomTheme(m)
    setModeState(m)
  }

  const actual = mode === 'system' ? systemScheme : mode
  return { mode, setMode, actual }
}
