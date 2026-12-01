import { Controller } from "@hotwired/stimulus";

// Lives on the bulk form and owns every tick on the list. The row checkboxes'
// checkedness is the selection; whether the selection bar shows is derived
// from it in skin.css. Checkbox state survives a Turbo snapshot and a
// back/forward-cache restore, so connect() rebuilds everything else from it.
export default class extends Controller {
  static targets = ["announcement", "count", "header", "row"];
  static values = {
    allLoadedMessage: String,
    clearedMessage: String,
    rowsSelectedMessage: String,
    selectedCount: String,
  };

  #refreshQueued = false;
  // Announcements mark a change of scope, not every tick, so the last
  // announced scope is remembered. A restored page starts from its own scope.
  #announcedScope = null;

  connect() {
    this.#refresh();
  }

  rowTargetConnected() {
    this.#queueRefresh();
  }

  rowTargetDisconnected() {
    this.#queueRefresh();
  }

  toggleAll() {
    const checked = this.headerTarget.checked;
    this.rowTargets.forEach((row) => (row.checked = checked));
    this.#refresh();
  }

  rowChanged() {
    this.#refresh();
  }

  clear() {
    this.rowTargets.forEach((row) => (row.checked = false));
    this.#refresh();
    // The button hides with the bar, so focus would otherwise drop to <body>.
    this.headerTarget.focus({ preventScroll: true });
  }

  // A later batch can deliver a row already on screen when records were added
  // meanwhile, and Turbo swaps in the new, unticked copy: carry the tick over.
  // While the header is ticked, the rows of each new batch arrive ticked too.
  carryTicks(event) {
    const stream = event.target;
    if (stream.action !== "append" || stream.target !== "list_rows") return;
    const all = this.headerTarget.checked;
    stream.templateElement.content
      .querySelectorAll("tr[id] [name='bulk_ids[]']")
      .forEach((checkbox) => {
        const shown = document.querySelector(
          `#${CSS.escape(checkbox.closest("tr").id)} [name='bulk_ids[]']`
        );
        if (all || shown?.checked) checkbox.setAttribute("checked", "");
      });
  }

  // A batch connects its rows one by one; one refresh covers them all.
  #queueRefresh() {
    if (this.#refreshQueued) return;
    this.#refreshQueued = true;
    queueMicrotask(() => {
      this.#refreshQueued = false;
      if (this.element.isConnected) this.#refresh();
    });
  }

  #refresh() {
    const rows = this.rowTargets;
    const checked = rows.filter((row) => row.checked).length;
    const all = rows.length > 0 && checked === rows.length;
    this.countTarget.textContent = this.#format(
      this.selectedCountValue,
      checked
    );
    this.headerTarget.checked = all;
    this.headerTarget.indeterminate = checked > 0 && !all;
    this.#announce(all ? "allLoaded" : checked > 0 ? "rows" : "none", checked);
  }

  #announce(scope, count) {
    const previous = this.#announcedScope;
    this.#announcedScope = scope;
    if (previous === null || previous === scope) return;
    const message = {
      allLoaded: this.allLoadedMessageValue,
      none: this.clearedMessageValue,
      rows: this.rowsSelectedMessageValue,
    }[scope];
    this.announcementTarget.textContent = this.#format(message, count);
  }

  #format(message, count) {
    return message.replace("%{count}", count);
  }
}
