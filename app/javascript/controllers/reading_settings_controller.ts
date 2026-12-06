import { Controller } from "@hotwired/stimulus"

// The redesign's reading settings. Choices are applied to <html> at once and
// saved in one cookie, which the server reads to render later pages already
// styled. NSFW choices reuse the three cookies the classic design reads.
type Settings = { theme: string; font: string; scale: number; flags: string[] }

const COOKIE = "reading_settings"
const ONE_YEAR = 60 * 60 * 24 * 365
const DEFAULTS: Settings = { theme: "auto", font: "site", scale: 1, flags: [] }
const NSFW_COOKIES: Record<string, Record<string, boolean>> = {
  hide: { banish_nsfw_completely: true, unblur_nsfw_on_mouseover: true, unblur_nsfw_always: false },
  blur: { banish_nsfw_completely: false, unblur_nsfw_on_mouseover: true, unblur_nsfw_always: false },
  show: { banish_nsfw_completely: false, unblur_nsfw_on_mouseover: true, unblur_nsfw_always: true }
}

export default class ReadingSettingsController extends Controller {
  static targets = ["panel", "opener", "menu"]

  declare readonly panelTarget: HTMLElement
  declare readonly hasPanelTarget: boolean
  declare readonly openerTargets: HTMLElement[]
  declare readonly menuTargets: HTMLDetailsElement[]

  private settings: Settings = DEFAULTS
  private readonly darkQuery = window.matchMedia("(prefers-color-scheme: dark)")

  connect(): void {
    this.settings = this.read()
    this.darkQuery.addEventListener("change", this.followDevice)
  }

  disconnect(): void {
    this.darkQuery.removeEventListener("change", this.followDevice)
  }

  toggle(): void {
    if (!this.hasPanelTarget) return

    this.setPanelOpen(this.panelTarget.hidden)
  }

  close(): void {
    if (this.hasPanelTarget) this.setPanelOpen(false)
    this.menuTargets.forEach((menu) => { menu.open = false })
  }

  closeOutside(event: MouseEvent): void {
    const target = event.target as Node
    const inside = [this.hasPanelTarget ? this.panelTarget : null, ...this.openerTargets, ...this.menuTargets]
      .some((el) => el?.contains(target))
    if (!inside) this.close()
  }

  toggleTheme(): void {
    this.update({ theme: document.documentElement.classList.contains("dark") ? "light" : "dark" })
  }

  choose(event: Event): void {
    const button = event.currentTarget as HTMLElement
    const { setting, value } = button.dataset
    if (setting === "theme" || setting === "font") this.update({ [setting]: value })
  }

  scale(event: Event): void {
    this.update({ scale: parseFloat((event.currentTarget as HTMLInputElement).value) })
  }

  flag(event: Event): void {
    const input = event.currentTarget as HTMLInputElement
    const flags = this.settings.flags.filter((flag) => flag !== input.value)
    this.update({ flags: input.checked ? [...flags, input.value] : flags })
  }

  nsfw(event: Event): void {
    const mode = (event.currentTarget as HTMLElement).dataset.value ?? "blur"
    window.setCookies(NSFW_COOKIES[mode] ?? NSFW_COOKIES.blur)
    const turbo = (window as unknown as { Turbo?: { visit(url: string, options?: object): void } }).Turbo
    turbo ? turbo.visit(window.location.href, { action: "replace" }) : window.location.reload()
  }

  private setPanelOpen(open: boolean): void {
    this.panelTarget.hidden = !open
    this.openerTargets.forEach((opener) => opener.setAttribute("aria-expanded", String(open)))
    if (open) this.menuTargets.forEach((menu) => { menu.open = false })
  }

  private update(changes: Partial<Settings>): void {
    this.settings = { ...this.settings, ...changes }
    document.cookie = `${COOKIE}=${encodeURIComponent(JSON.stringify(this.settings))}; max-age=${ONE_YEAR}; path=/; SameSite=Lax`
    this.apply()
  }

  private apply(): void {
    const root = document.documentElement
    const { theme, font, scale, flags } = this.settings
    root.dataset.theme = theme
    root.classList.toggle("dark", theme === "dark" || (theme === "auto" && this.darkQuery.matches))
    root.classList.toggle("rs-font-easy", font === "easy")
    root.classList.toggle("rs-font-hyper", font === "hyper")
    ;["roomy", "contrast", "still", "underline"].forEach((flag) => root.classList.toggle(`rs-${flag}`, flags.includes(flag)))
    root.style.setProperty("--rs-scale", String(scale))

    this.element.querySelectorAll<HTMLElement>("[data-setting][data-value]").forEach((button) => {
      const current = String(this.settings[button.dataset.setting as keyof Settings])
      button.setAttribute("aria-pressed", String(current === button.dataset.value))
    })
  }

  private readonly followDevice = (): void => {
    if (this.settings.theme === "auto") this.apply()
  }

  private read(): Settings {
    const raw = document.cookie.split("; ").find((pair) => pair.startsWith(`${COOKIE}=`))
    if (!raw) return { ...DEFAULTS }

    try {
      return { ...DEFAULTS, ...JSON.parse(decodeURIComponent(raw.slice(COOKIE.length + 1))) }
    } catch {
      return { ...DEFAULTS }
    }
  }
}
