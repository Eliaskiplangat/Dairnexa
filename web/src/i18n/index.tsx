import { createContext, useCallback, useContext, useMemo, useState, type ReactNode } from 'react'
import { en, sw, type MessageKey } from './messages'

export type Language = 'en' | 'sw'

const STORAGE_KEY = 'cheboin.language'
const dictionaries: Record<Language, Record<MessageKey, string>> = { en, sw }

export type Params = Record<string, string | number>

/** Looks up a string and fills in {placeholders}. Falls back to English, then the key. */
export function translate(language: Language, key: MessageKey, params?: Params): string {
  const template = dictionaries[language][key] ?? en[key] ?? key
  if (!params) return template
  return template.replace(/\{(\w+)\}/g, (_match, name: string) => String(params[name] ?? `{${name}}`))
}

export function detectLanguage(): Language {
  try {
    const saved = localStorage.getItem(STORAGE_KEY)
    if (saved === 'en' || saved === 'sw') return saved
  } catch {
    // storage unavailable: fall through to the browser's language
  }
  return typeof navigator !== 'undefined' && navigator.language?.toLowerCase().startsWith('sw') ? 'sw' : 'en'
}

interface I18nValue {
  language: Language
  setLanguage: (language: Language) => void
  t: (key: MessageKey, params?: Params) => string
}

const I18nContext = createContext<I18nValue | null>(null)

export function I18nProvider({ children, initial }: { children: ReactNode; initial?: Language }) {
  const [language, setLanguageState] = useState<Language>(initial ?? detectLanguage())

  const setLanguage = useCallback((next: Language) => {
    setLanguageState(next)
    try {
      localStorage.setItem(STORAGE_KEY, next)
    } catch {
      // not being able to remember the choice is not worth interrupting anyone
    }
    document.documentElement.lang = next
  }, [])

  const value = useMemo<I18nValue>(
    () => ({ language, setLanguage, t: (key, params) => translate(language, key, params) }),
    [language, setLanguage],
  )

  return <I18nContext.Provider value={value}>{children}</I18nContext.Provider>
}

export function useI18n(): I18nValue {
  const value = useContext(I18nContext)
  if (!value) throw new Error('useI18n must be used inside <I18nProvider>')
  return value
}
