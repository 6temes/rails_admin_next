# frozen_string_literal: true

# Host-side overrides, appended to the engine's importmap by RailsAdminNext::Engine ("RailsAdminNext assets").
# Point the `rails_admin` entrypoint at this app's own module so it can start ActiveStorage and install
# the dom_ready test hooks on top of the engine base. All library pins (@rails/activestorage, trix, …)
# are inherited from the engine importmap, so they are not repeated here.
#
# With Trix the entrypoint also imports the editor itself, as hosts did before the engine loaded it,
# so those hosts stay covered. With Lexxy it imports no editor, leaving delivery to the engine alone.
pin "rails_admin", to: defined?(Lexxy::Engine) ? "rails_admin_no_editor.js" : "rails_admin.js", preload: true
