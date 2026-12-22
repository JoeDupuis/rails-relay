import { Controller } from "@hotwired/stimulus"

export default class extends Controller {
  connect() {
    this.boundClose = this.closeOnOutside.bind(this)
    this.boundKeydown = this.closeOnEscape.bind(this)
  }

  disconnect() {
    this.stopListening()
  }

  toggle() {
    if (this.element.open) {
      document.addEventListener("click", this.boundClose)
      document.addEventListener("keydown", this.boundKeydown)
    } else {
      this.stopListening()
    }
  }

  closeOnOutside(event) {
    if (!this.element.contains(event.target)) this.element.open = false
  }

  closeOnEscape(event) {
    if (event.key === "Escape") this.element.open = false
  }

  stopListening() {
    document.removeEventListener("click", this.boundClose)
    document.removeEventListener("keydown", this.boundKeydown)
  }
}
