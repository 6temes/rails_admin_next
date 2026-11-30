import { Controller } from "@hotwired/stimulus";

// Reloads a running background delete's banner frame. The frame's new content brings its own
// controller while the delete runs and none once it has ended, so polling stops with the swap.
export default class extends Controller {
  static values = { url: String, interval: Number };

  connect() {
    this.frame = this.element.closest("turbo-frame");
    // A failed request leaves this content in place, so the next poll is scheduled again.
    this.retry = () => this.#schedule();
    this.frame.addEventListener("turbo:fetch-request-error", this.retry);
    this.#schedule();
  }

  disconnect() {
    clearTimeout(this.timer);
    this.frame.removeEventListener("turbo:fetch-request-error", this.retry);
  }

  #schedule() {
    clearTimeout(this.timer);
    this.timer = setTimeout(() => this.#poll(), this.intervalValue);
  }

  #poll() {
    if (this.frame.getAttribute("src")) {
      this.frame.reload();
    } else {
      this.frame.src = this.urlValue;
    }
  }
}
