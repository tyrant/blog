import { Controller } from "@hotwired/stimulus"

// Holds each quotation to a few lines. One that runs longer is cut at a word,
// ending "…”" and its Read more link, all inside those lines. It fits them again
// when the width, the fonts or the reading settings change. Without the script
// every quotation shows in full.
//
// Each quote target holds a .rd-quote__words span (the quotation's text) and a
// hidden .rd-quote__more span (the link).
export default class ClampController extends Controller {
  static targets = ["quote"]
  static values = { lines: { type: Number, default: 3 } }

  declare readonly quoteTargets: HTMLElement[]
  declare readonly linesValue: number

  private width = 0
  private frame = 0
  private resizeObserver?: ResizeObserver
  private settingsObserver?: MutationObserver

  connect(): void {
    this.resizeObserver = new ResizeObserver(() => {
      const width = (this.element as HTMLElement).clientWidth
      if (width === this.width) return

      this.width = width
      this.schedule()
    })
    this.resizeObserver.observe(this.element)
    // The reading settings change the font, its size and the spacing by class.
    this.settingsObserver = new MutationObserver(() => this.schedule())
    this.settingsObserver.observe(document.documentElement, { attributes: true, attributeFilter: ["class"] })
    document.fonts?.ready.then(() => this.schedule())
  }

  disconnect(): void {
    cancelAnimationFrame(this.frame)
    this.resizeObserver?.disconnect()
    this.settingsObserver?.disconnect()
  }

  private schedule(): void {
    cancelAnimationFrame(this.frame)
    this.frame = requestAnimationFrame(() => this.quoteTargets.forEach((quote) => this.fit(quote)))
  }

  private fit(quote: HTMLElement): void {
    const words = quote.querySelector<HTMLElement>(".rd-quote__words")
    const more = quote.querySelector<HTMLElement>(".rd-quote__more")
    if (!words || !more) return

    // Kept on the element so a page Turbo restores from its cache starts whole.
    const full = (words.dataset.full ??= words.textContent ?? "")
    words.textContent = full
    more.hidden = true
    const limit = this.linesValue * this.lineHeight(quote) + 2
    if (quote.offsetHeight <= limit) return

    more.hidden = false
    const parts = full.split(/\s+/)
    const cut = (count: number): string => `${parts.slice(0, count).join(" ").replace(/[\s,.;:!?…–—-]+$/, "")}…`
    let low = 1
    let high = parts.length - 1
    let best = 1
    while (low <= high) {
      const middle = (low + high) >> 1
      words.textContent = cut(middle)
      if (quote.offsetHeight <= limit) {
        best = middle
        low = middle + 1
      } else {
        high = middle - 1
      }
    }
    words.textContent = cut(best)
  }

  private lineHeight(element: HTMLElement): number {
    const style = getComputedStyle(element)
    const height = parseFloat(style.lineHeight)
    return Number.isNaN(height) ? parseFloat(style.fontSize) * 1.2 : height
  }
}
