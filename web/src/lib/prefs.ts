/** Small conveniences remembered on this phone, such as the last price charged. */

export function loadLastPrice(farmId: string): string {
  try {
    return localStorage.getItem(`cheboin.lastPrice.${farmId}`) ?? ''
  } catch {
    return ''
  }
}

export function saveLastPrice(farmId: string, price: string): void {
  try {
    localStorage.setItem(`cheboin.lastPrice.${farmId}`, price)
  } catch {
    // forgetting the price is only an inconvenience
  }
}
