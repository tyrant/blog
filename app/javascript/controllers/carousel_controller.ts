import { Controller } from "@hotwired/stimulus"

const PAUSED_KEY = "carousel-paused"

// Steps a scroll-snapping track one slide at a time, wrapping at either end, and
// moves on by itself every interval until the reader pauses it. It also waits
// while the pointer rests on a quotation, while a link in one has keyboard
// focus, and while it's off screen or the tab is hidden. Any scroll, by hand or
// by button, starts the count again. With motion reduced it starts paused.
export default class CarouselController extends Controller {
  static targets = ["track", "toggle"]
  static values = { interval: { type: Number, default: 10000 } }

  declare readonly trackTarget: HTMLElement
  declare readonly toggleTarget: HTMLButtonElement
  declare readonly hasToggleTarget: boolean
  declare readonly intervalValue: number

  private playing = false
  private readonly holds = new Set<string>()
  private timer?: number
  private observer?: IntersectionObserver

  connect(): void {
    if (!this.hasToggleTarget) return

    this.toggleTarget.hidden = false
    this.playing = !this.still && !this.pausedBefore
    this.render()

    const track = this.trackTarget
    track.addEventListener("pointerenter", this.pointerEnter)
    track.addEventListener("pointerleave", this.pointerLeave)
    track.addEventListener("focusin", this.focusIn)
    track.addEventListener("focusout", this.focusOut)
    track.addEventListener("scroll", this.restart, { passive: true })
    document.addEventListener("visibilitychange", this.visibilityChange)
    this.visibilityChange()
    this.observer = new IntersectionObserver(([entry]) => this.hold("offscreen", !entry.isIntersecting))
    this.observer.observe(this.element)
    this.restart()
  }

  disconnect(): void {
    window.clearTimeout(this.timer)
    this.observer?.disconnect()
    if (!this.hasToggleTarget) return

    const track = this.trackTarget
    track.removeEventListener("pointerenter", this.pointerEnter)
    track.removeEventListener("pointerleave", this.pointerLeave)
    track.removeEventListener("focusin", this.focusIn)
    track.removeEventListener("focusout", this.focusOut)
    track.removeEventListener("scroll", this.restart)
    document.removeEventListener("visibilitychange", this.visibilityChange)
  }

  next(): void {
    this.step(1)
  }

  previous(): void {
    this.step(-1)
  }

  // The reader's choice, remembered for the quotations on later pages too.
  toggle(): void {
    this.playing = !this.playing
    try {
      if (this.playing) localStorage.removeItem(PAUSED_KEY)
      else localStorage.setItem(PAUSED_KEY, "1")
    } catch {
      // Storage blocked: the choice lasts for this page only.
    }
    this.render()
    this.restart()
  }

  private step(direction: number): void {
    const track = this.trackTarget
    const width = track.clientWidth
    const last = track.scrollWidth - width
    const target = track.scrollLeft + direction * width
    const left = target > last + 1 ? 0 : target < -1 ? last : target
    track.scrollTo({ left, behavior: this.still ? "auto" : "smooth" })
    this.restart()
  }

  // Counts a whole interval from now, unless paused or held.
  private readonly restart = (): void => {
    window.clearTimeout(this.timer)
    if (!this.playing || this.holds.size > 0) return

    this.timer = window.setTimeout(() => this.step(1), this.intervalValue)
  }

  private hold(reason: string, on: boolean): void {
    if (on === this.holds.has(reason)) return

    if (on) this.holds.add(reason)
    else this.holds.delete(reason)
    this.restart()
  }

  private render(): void {
    this.toggleTarget.setAttribute("aria-label", this.playing ? "Pause quotations" : "Play quotations")
    this.toggleTarget.dataset.playing = String(this.playing)
  }

  // A tap also fires pointerenter, with no pointerleave until the next tap
  // elsewhere, so only a mouse resting on a quotation holds it.
  private readonly pointerEnter = (event: PointerEvent): void => {
    if (event.pointerType === "mouse") this.hold("pointer", true)
  }

  private readonly pointerLeave = (): void => this.hold("pointer", false)

  private readonly focusIn = (event: FocusEvent): void => {
    if ((event.target as HTMLElement).matches(":focus-visible")) this.hold("focus", true)
  }

  private readonly focusOut = (event: FocusEvent): void => {
    if (!this.trackTarget.contains(event.relatedTarget as Node | null)) this.hold("focus", false)
  }

  private readonly visibilityChange = (): void => this.hold("hidden", document.hidden)

  private get still(): boolean {
    return document.documentElement.classList.contains("rs-still") ||
      window.matchMedia("(prefers-reduced-motion: reduce)").matches
  }

  private get pausedBefore(): boolean {
    try {
      return localStorage.getItem(PAUSED_KEY) === "1"
    } catch {
      return false
    }
  }
}
