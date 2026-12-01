# Security posture

The admin is a privileged surface. This engine ships the request-forgery, framing, and
destructive-action controls itself; a few things are left for the host to opt into.

## Always on

- **CSRF.** `protect_from_forgery(with: :exception)` is hardcoded. A non-GET request without a
  valid token is rejected (`ActionController::InvalidAuthenticityToken` → HTTP 422). There is no
  host-configurable forgery option to weaken it.
- **Clickjacking.** Every admin response carries `X-Frame-Options: SAMEORIGIN`.
- **Export.** The CSV/JSON/XML data stream requires a non-GET, CSRF-protected request; `GET` only
  renders the export form, so the table can't be exfiltrated via a crafted link.
- **Serialization.** JSON and XML output is limited to the fields the section shows (`list`,
  `show` or `export`). A submitted export `schema` is intersected with the export fields, so it
  can't name a hidden column, an association the export doesn't show, or a method to call.
- **Pundit scopes fail closed.** A model whose policy has no `Scope` lists no records, rather
  than all of them.
- **ActionPolicy scopes fail closed.** A model with no policy, or whose policy has no default
  `relation_scope`, lists no records. A rule the policy does not define (`history?`,
  `show_in_app?`, `export?`, a custom authorization key) resolves to the policy's `manage?`, so a
  permissive `manage?` grants every admin action the policy leaves undefined.
- **ActionPolicy context fails loudly.** A context key a policy declares that the host omits, or
  whose block returns `nil`, raises `ActionPolicy::AuthorizationContextMissing` on every adapter
  check rather than listing or allowing anything; `user` cannot be replaced through `context:`.
- **Destructive actions.** `delete` and `bulk_delete` render a confirmation page and additionally
  carry `data-turbo-confirm` on the destructive submit (Turbo's confirmation, not `@rails/ujs`).
  A bulk delete of every matching record binds its confirmation to a SHA-256 digest of the
  matching primary keys: if the set differs at submit, nothing is deleted and the confirmation is
  shown again, so a record that starts matching afterwards is never deleted unconfirmed. A
  background delete asks `destroy?` of each record in the request, before any job runs, and its
  progress endpoint answers only the ids in the caller's session.
- **Mass assignment.** Submitted attributes are sliced to the model config's `visible_fields`
  before `permit!`, at the top level and at every nested depth, regardless of the submitted
  nested-attributes cardinality (hash or array). At nested depth the slice also drops the child's
  link back to the record being edited — the field the subform does not draw — so a crafted
  back-reference cannot move a nested record onto a different parent.

## Content Security Policy (opt-in)

The engine enforces **no** CSP by default. When you opt in, it applies the policy per-request to
admin responses only (never to the host app) and threads a per-request nonce onto the tags it
emits — the importmap JSON, the import entry point and its module preloads, the index
column-width `<style>`, and the engine's stylesheet and style-preload links — so a `:self` +
nonce policy does not block the admin's own assets.

```ruby
# config/initializers/rails_admin_next.rb
RailsAdminNext.config do |config|
  config.content_security_policy do |policy|
    policy.default_src :self
    policy.script_src  :self
    policy.style_src   :self, :unsafe_inline # see note below
    policy.img_src     :self, :data
    policy.font_src    :self
    policy.connect_src :self
  end
end
```

Tune it without breaking pages first by reporting only:

```ruby
RailsAdminNext.config do |config|
  config.content_security_policy(report_only: true) do |policy|
    policy.default_src :self
  end
end
```

> **Note on `style-src`.** The admin still renders inline `style="…"` attributes, which a CSP
> nonce cannot cover (nonces apply to `<script>`/`<style>` elements, not style attributes), so a
> `style-src` directive needs `:unsafe_inline` for now. The engine's own `<style>` element (the
> index column-width block) is nonced. The remaining attributes:
>
> - the `#loading` badge's positioning in the layout, the delete-notice `<li>` spacing, the
>   polymorphic association select's float and the filtering multiselect's "new" link margin:
>   static values, removable by moving them into the stylesheet;
> - `display:none` on the `#loading` badge, on the form builder's legend for the default
>   fieldset, on the file-upload delete toggle and its checkbox, and on the multiple-file-upload
>   keep and delete checkboxes: hidden or conditional initial state, removable by switching to the
>   `hidden` attribute. The badge and the delete toggle are shown by script setting
>   `style.display = ""`, which cannot undo `hidden`, so that script must toggle `hidden` instead;
> - the dashboard's `.progress` margin (static);
> - two per-record dynamic values that genuinely resist removal: each dashboard progress bar's
>   `width: N%` (it would need the nonced-`<style>` route or a native `<progress>` element) and
>   the color field's `color:` on its displayed value.
>
> Once those are reauthored, `:unsafe_inline` can be dropped.
