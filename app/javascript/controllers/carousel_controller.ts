import { Controller } from "@hotwired/stimulus"

// Steps a scroll-snapping track one slide at a time, wrapping at either end.
export default class CarouselController extends Controller {
  static targets = ["track"]

  declare readonly trackTarget: HTMLElement

  next(): void {
    this.step(1)
  }

  previous(): void {
    this.step(-1)
  }

  private step(direction: number): void {
    const track = this.trackTarget
    const width = track.clientWidth
    const last = track.scrollWidth - width
    const target = track.scrollLeft + direction * width
    const left = target > last + 1 ? 0 : target < -1 ? last : target
    const still = document.documentElement.classList.contains("rs-still") ||
      window.matchMedia("(prefers-reduced-motion: reduce)").matches
    track.scrollTo({ left, behavior: still ? "auto" : "smooth" })
  }
}
