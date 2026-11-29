import { Controller } from "@hotwired/stimulus";

// Lives on a pending next-batch <turbo-frame>, which arrives without a src so
// that Turbo does not load it on its own: the frame lands where the previous
// one stood, a repaint before the rows above it, and Turbo's lazy loading
// would fetch it from there. This controller gives it its src one viewport
// before it scrolls into view, and turns a failed load into an error with a
// Retry link.
//
// State stays in attributes (`src`, Turbo's `busy`, `data-load-error`) and the
// strings arrive as values, because a restored page snapshot keeps attributes
// but not JS fields, and Stimulus connects before I18n is initialised.
export default class extends Controller {
  static targets = ["error", "link"];
  static values = { src: String, error: String, retryLabel: String };

  #observer;
  #pendingObserve;

  // Observing waits a repaint, for the rows above the frame to land.
  connect() {
    if (this.element.src) return;
    this.#pendingObserve = requestAnimationFrame(() => {
      this.#observer = new IntersectionObserver(
        (entries) => {
          if (entries.some((entry) => entry.isIntersecting)) this.#loadNow();
        },
        { rootMargin: `0px 0px ${window.innerHeight}px 0px` }
      );
      this.#observer.observe(this.element);
    });
  }

  disconnect() {
    this.#stopObserving();
  }

  failed() {
    this.#showError();
  }

  // A response without this frame (a server error page) would otherwise
  // replace the frame with "Content missing" and throw. A redirected one is
  // where the server sent the reader instead, such as the sign-in page once
  // the session ended, so it is shown rather than retried.
  missing(event) {
    event.preventDefault();
    const { response, visit } = event.detail;
    if (response.redirected) return visit(response);
    this.#showError();
  }

  // Following the link would dispatch turbo:click, which shows the global
  // loading badge that only a full page render hides.
  load(event) {
    event.preventDefault();
    if (!("loadError" in this.element.dataset)) return this.#loadNow();

    delete this.element.dataset.loadError;
    this.errorTarget.textContent = "";
    this.element.reload();
  }

  #loadNow() {
    this.#stopObserving();
    this.element.src ||= this.srcValue;
  }

  #stopObserving() {
    cancelAnimationFrame(this.#pendingObserve);
    this.#observer?.disconnect();
  }

  #showError() {
    this.element.dataset.loadError = "";
    this.errorTarget.textContent = this.errorValue;
    this.linkTarget.textContent = this.retryLabelValue;
  }
}
