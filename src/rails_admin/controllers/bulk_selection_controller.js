import { Controller } from "@hotwired/stimulus";

// Lives on the bulk form and owns every tick on the list. The row checkboxes'
// checkedness is the explicit selection, and the all-matching fieldset's
// `disabled` flag says whether it extends to every record the filter matches;
// what the selection bar shows is derived from those two in skin.css. Both
// survive a Turbo snapshot and a back/forward-cache restore, so connect()
// rebuilds everything else from them.
export default class extends Controller {
  static targets = [
    "allMatching",
    "allMatchingText",
    "announcement",
    "count",
    "header",
    "row",
  ];
  static values = {
    allLoadedMessage: String,
    clearedMessage: String,
    loadedSelectedCount: String,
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
    if (!checked) this.allMatchingTarget.disabled = true;
    this.#refresh();
  }

  rowChanged(event) {
    if (!event.target.checked) this.allMatchingTarget.disabled = true;
    this.#refresh();
  }

  selectAllMatching() {
    this.allMatchingTarget.disabled = false;
    this.#refresh();
    // The offer hides once used; the menu is what the reader wants next.
    document.getElementById("bulk_menu_toggle")?.focus();
  }

  // An all-matching submit names its records by the filter, and a deep
  // selection's ids would overflow Rack's parameter limit.
  dropIds(event) {
    if (this.#allMatching) event.formData.delete("bulk_ids[]");
  }

  clear() {
    this.rowTargets.forEach((row) => (row.checked = false));
    this.allMatchingTarget.disabled = true;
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
    const all = this.headerTarget.checked || this.#allMatching;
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

  get #allMatching() {
    return !this.allMatchingTarget.disabled;
  }

  // The same test skin.css uses to show the offer: a batch frame that has not
  // loaded yet still holds its status line.
  get #moreToLoad() {
    return (
      this.element.querySelector(".list-batch > .list-batch-status") !== null
    );
  }

  #refresh() {
    const rows = this.rowTargets;
    const checked = rows.filter((row) => row.checked).length;
    const all = rows.length > 0 && checked === rows.length;
    const partial = all && this.#moreToLoad;
    this.countTarget.textContent = this.#format(
      partial ? this.loadedSelectedCountValue : this.selectedCountValue,
      checked
    );
    this.headerTarget.checked = all;
    this.headerTarget.indeterminate = checked > 0 && !all;
    this.#announce(this.#scope(all, checked), checked);
  }

  #scope(all, checked) {
    if (this.#allMatching) return "allMatching";
    if (all) return "allLoaded";
    return checked > 0 ? "rows" : "none";
  }

  #announce(scope, count) {
    const previous = this.#announcedScope;
    this.#announcedScope = scope;
    if (previous === null || previous === scope) return;
    const message = {
      allLoaded: this.allLoadedMessageValue,
      allMatching: this.allMatchingTextTarget.textContent,
      none: this.clearedMessageValue,
      rows: this.rowsSelectedMessageValue,
    }[scope];
    this.announcementTarget.textContent = this.#format(message, count);
  }

  #format(message, count) {
    return message.replace("%{count}", count);
  }
}
