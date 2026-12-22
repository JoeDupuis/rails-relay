import { Controller } from "@hotwired/stimulus"

export default class extends Controller {
  static targets = ["input", "item"]

  focusShortcut(event) {
    if (event.key.toLowerCase() !== "k" || !(event.metaKey || event.ctrlKey)) return

    event.preventDefault()
    this.element.classList.add("-open")
    this.inputTarget.focus()
    this.inputTarget.select()
  }

  filter() {
    const query = this.inputTarget.value.trim().toLowerCase()

    this.itemTargets.forEach((link) => {
      const row = link.closest("li")
      const matches = query === "" || link.textContent.toLowerCase().includes(query)
      row.hidden = !matches
    })
  }

  navigate(event) {
    if (event.key === "Escape") {
      this.clear()
      this.inputTarget.blur()
    } else if (event.key === "Enter") {
      const first = this.itemTargets.find((link) => !link.closest("li").hidden)
      if (!first) return

      event.preventDefault()
      this.clear()
      first.click()
    }
  }

  clear() {
    this.inputTarget.value = ""
    this.filter()
  }
}
