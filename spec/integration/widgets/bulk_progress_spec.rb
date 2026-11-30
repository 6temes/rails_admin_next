# frozen_string_literal: true

require "spec_helper"

RSpec.describe "Background bulk delete banner", type: :request do
  subject { page }

  before do
    FactoryBot.create_list(:player, 4)
    RailsAdminNext.config do |c|
      c.actions do
        dashboard
        index
        bulk_delete { background_threshold 0 }
      end
    end
  end

  def start_background_delete
    visit index_path(model_name: "player")
    find("#bulk_form input.toggle").click
    find("#bulk_menu_toggle").click
    find("a.bulk-link[data-bulk-action='bulk_delete']").click
    accept_confirm { click_button "Yes, I'm sure" }
    is_expected.to have_css(".bulk-deletion progress")
  end

  def show_tab(visible)
    page.execute_script(<<~JS, !visible)
      Object.defineProperty(document, "hidden", {configurable: true, get: () => arguments[0]});
      document.dispatchEvent(new Event("visibilitychange"));
    JS
  end

  def count_polls
    page.execute_script(<<~JS)
      window.polls = 0;
      document.addEventListener("turbo:before-fetch-request", () => window.polls++);
    JS
  end

  it "polls a running delete until it shows the result, without a page load", :aggregate_failures, js: true do
    start_background_delete
    is_expected.to have_content("0 of 4")
    page.execute_script("window.withoutReload = true")

    perform_enqueued_jobs
    is_expected.to have_content("4 deleted, 0 failed", wait: 6)
    expect(page.evaluate_script("window.withoutReload")).to be true
    is_expected.to have_no_css("[data-controller~='bulk-progress']")
  end

  it "polls nothing while the tab is hidden and once as soon as it is shown", :aggregate_failures, js: true do
    start_background_delete
    count_polls
    show_tab(false)
    perform_enqueued_jobs

    sleep 2.5
    expect(page.evaluate_script("window.polls")).to eq 0
    is_expected.to have_content("0 of 4")

    show_tab(true)
    is_expected.to have_content("4 deleted, 0 failed", wait: 1)
  end
end
