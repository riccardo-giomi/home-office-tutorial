import { Controller } from "@hotwired/stimulus"

// A list that includes today opens on the start of today's container, so its title (the day being looked at)
// is in view whatever it holds. Once per page shown: a refresh of the same page keeps this element, so a tick
// or a change made in the dialog does not move the page.
export default class extends Controller {
  connect() {
    requestAnimationFrame(() => this.element.querySelector("[data-today]")?.scrollIntoView({ block: "start" }))
  }
}
