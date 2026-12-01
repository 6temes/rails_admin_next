import { Controller } from "@hotwired/stimulus";

// Reloads a running background delete's banner frame. The frame's new content brings its own
// controller while the delete runs and none once it has ended, so polling stops with the swap.
// A hidden tab polls nothing; it catches up with one poll as soon as it is shown again.
export default class extends Controller {
  static values = { url: String, interval: Number };

  connect() {
    this.frame = this.element.closest("turbo-frame");
    // A failed request leaves this content in place, so the next poll is scheduled again. An
    // error page would otherwise replace the banner and end the polling with it.
    this.retry = () => this.#schedule();
    this.keepOnError = (event) => {
      if (event.detail.fetchResponse.succeeded) return;
      event.preventDefault();
      this.#schedule();
    };
    this.visibilityChanged = () =>
      document.hidden ? clearTimeout(this.timer) : this.#poll();
    this.frame.addEventListener("turbo:fetch-request-error", this.retry);
    this.frame.addEventListener(
      "turbo:before-fetch-response",
      this.keepOnError
    );
    document.addEventListener("visibilitychange", this.visibilityChanged);
    this.#schedule();
  }

  disconnect() {
    clearTimeout(this.timer);
    this.frame.removeEventListener("turbo:fetch-request-error", this.retry);
    this.frame.removeEventListener(
      "turbo:before-fetch-response",
      this.keepOnError
    );
    document.removeEventListener("visibilitychange", this.visibilityChanged);
  }

  #schedule() {
    clearTimeout(this.timer);
    if (document.hidden) return;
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
