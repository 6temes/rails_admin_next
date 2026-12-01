# frozen_string_literal: true

# Host-side overrides, appended to the engine's importmap by RailsAdminNext::Engine ("RailsAdminNext assets").
# Point the `rails_admin` entrypoint at this app's own module so it can start ActiveStorage and install
# the dom_ready test hooks on top of the engine base. All library pins (@rails/activestorage, trix, …)
# are inherited from the engine importmap, so they are not repeated here.
#
# With Trix the entrypoint also imports the editor itself, covering hosts that do; with Lexxy it
# imports none, so the engine alone delivers it.
pin "rails_admin", to: defined?(Lexxy::Engine) ? "rails_admin_no_editor.js" : "rails_admin.js", preload: true
