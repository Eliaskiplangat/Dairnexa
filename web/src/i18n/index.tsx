import { createContext, useContext, useMemo, type ReactNode } from 'react'
import { en, type MessageKey } from './messages'

export type Language = 'en'

const dictionaries: Record<Language, Record<MessageKey, string>> = { en }

export type Params = Record<string, string | number>

/** Looks up a string and fills in {placeholders}. Falls back to English, then the key. */
export function translate(language: Language, key: MessageKey, params?: Params): string {
  const template = dictionaries[language][key] ?? en[key] ?? key
  if (!params) return template
  return template.replace(/\{(\w+)\}/g, (_match, name: string) => String(params[name] ?? `{${name}}`))
}

export function detectLanguage(): Language {
  return 'en'
}

interface I18nValue {
  language: Language
  t: (key: MessageKey, params?: Params) => string
}

const I18nContext = createContext<I18nValue | null>(null)

export function I18nProvider({ children }: { children: ReactNode }) {
  const language: Language = 'en'
  document.documentElement.lang = 'en'

  const value = useMemo<I18nValue>(
    () => ({ language, t: (key, params) => translate(language, key, params) }),
    [language],
  )

  return <I18nContext.Provider value={value}>{children}</I18nContext.Provider>
}

export function useI18n(): I18nValue {
  const value = useContext(I18nContext)
  if (!value) throw new Error('useI18n must be used inside <I18nProvider>')
  return value
}
