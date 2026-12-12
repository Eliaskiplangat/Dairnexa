/** An M-Pesa code is 8 to 12 letters and digits (normally 10), as on the confirmation SMS. */
const MPESA_CODE = /^[A-Z0-9]{8,12}$/

export type ParsedMpesaCode = { ok: true; code: string | null } | { ok: false }

/** Blank means "no code". Anything else is tidied up (spaces, letter case) and checked. */
export function parseMpesaCode(input: string): ParsedMpesaCode {
  const code = input.trim().toUpperCase()
  if (code === '') return { ok: true, code: null }
  return MPESA_CODE.test(code) ? { ok: true, code } : { ok: false }
}
