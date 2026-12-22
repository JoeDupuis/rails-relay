import { Controller } from "@hotwired/stimulus"

const CHECK_EVERY = 60 * 1000

export default class extends Controller {
  static values = { url: String, current: String }

  connect() {
    this.boundCheck = this.check.bind(this)
    this.timer = setInterval(this.boundCheck, CHECK_EVERY)
    window.addEventListener("focus", this.boundCheck)
    document.addEventListener("visibilitychange", this.boundCheck)
  }

  disconnect() {
    clearInterval(this.timer)
    window.removeEventListener("focus", this.boundCheck)
    document.removeEventListener("visibilitychange", this.boundCheck)
  }

  async check() {
    if (!this.urlValue || this.checking) return
    this.checking = true

    try {
      const response = await fetch(this.urlValue, { headers: { Accept: "application/json" }, cache: "no-store" })
      if (!response.ok) return

      const { version } = await response.json()
      if (version && version !== this.currentValue) this.reloadWhenIdle()
    } catch {
    } finally {
      this.checking = false
    }
  }

  reloadWhenIdle() {
    const field = document.querySelector(".message-input .field")
    const typing = field && document.activeElement === field && field.value.trim() !== ""
    if (!typing) window.location.reload()
  }
}
