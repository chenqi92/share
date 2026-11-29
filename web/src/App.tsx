import { useState } from 'react'
import { useTranslation } from 'react-i18next'
import { BrowserChrome } from './components/BrowserChrome'
import { IncomingPrompts } from './components/IncomingPrompts'
import { useEngine, useEngineConnection } from './hooks/useEngine'
import { useTheme } from './hooks/useTheme'
import { ChatPage } from './pages/ChatPage'
import { ClipboardPage } from './pages/ClipboardPage'
import { HistoryPage } from './pages/HistoryPage'
import { MainPage } from './pages/MainPage'
import { PairingPage } from './pages/PairingPage'
import { ReceivePage } from './pages/ReceivePage'
import { SettingsPage } from './pages/SettingsPage'
import { TransferPage } from './pages/TransferPage'

const PAGES = [
  { id: 'main' },
  { id: 'chat' },
  { id: 'radar' },
  { id: 'receive' },
  { id: 'transfer' },
  { id: 'clipboard' },
  { id: 'history' },
  { id: 'pairing' },
  { id: 'settings' },
] as const

type PageId = (typeof PAGES)[number]['id']

function initialPage(): PageId {
  if (typeof window === 'undefined') return 'main'
  const params = new URLSearchParams(window.location.search)
  const q = params.get('page') ?? params.get('screen')
  return (PAGES.find((p) => p.id === q)?.id as PageId) ?? 'main'
}

function useChromeWrapper(): boolean {
  if (typeof window === 'undefined') return false
  return new URLSearchParams(window.location.search).get('chrome') === '1'
}

export function App() {
  useEngineConnection()
  useTheme()
  const { t } = useTranslation()
  const [selectedPage, setPage] = useState<PageId>(() => initialPage())
  const engineMode = useEngine((s) => s.mode)
  const conn = useEngine((s) => s.conn)
  const showChrome = useChromeWrapper()

  const page: PageId = engineMode === 'live' && conn !== 'open' ? 'pairing' : selectedPage

  const pageNode =
    page === 'main' ? <MainPage /> :
    page === 'radar' ? <MainPage initialView="radar" /> :
    page === 'chat' ? <ChatPage /> :
    page === 'receive' ? <ReceivePage /> :
    page === 'transfer' ? <TransferPage /> :
    page === 'clipboard' ? <ClipboardPage /> :
    page === 'history' ? <HistoryPage /> :
    page === 'pairing' ? <PairingPage onSend={() => setPage('main')} /> :
    <SettingsPage />

  const url = `https://meshdrop.local/${page === 'main' ? '' : page}`

  return (
    <div
      className="glacier-canvas"
      style={{
        minHeight: '100vh',
        height: '100vh',
        display: 'flex',
        flexDirection: 'column',
        color: 'var(--text)',
      }}
    >
      {showChrome ? (
        <main style={{ flex: 1, padding: 16, display: 'flex', minHeight: 0 }}>
          <BrowserChrome url={url} hint={t('browserChrome.roomHint', { room: t('app.roomLiving') })}>
            {pageNode}
          </BrowserChrome>
        </main>
      ) : (
        <main style={{ flex: 1, minHeight: 0, display: 'flex', flexDirection: 'column' }}>
          {pageNode}
        </main>
      )}

      {page !== 'receive' && <IncomingPrompts />}
    </div>
  )
}
