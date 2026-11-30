# frozen_string_literal: true

require "spec_helper"

RSpec.describe "Bulk selection bar", type: :request do
  subject { page }

  before { RailsAdminNext.config.default_items_per_page = 20 }

  it "renders the bulk menu inside the bar, out of the contextual tabs", :aggregate_failures do
    FactoryBot.create_list(:player, 3)
    visit index_path(model_name: "player")

    is_expected.to have_css("#bulk_form .selection-bar #bulk_menu a.bulk-link[data-bulk-action='bulk_delete']", text: "Delete selected Players", visible: :all)
    is_expected.to have_css("#bulk_form .selection-bar #bulk_menu a.bulk-link[data-bulk-action='export']", text: "Export selected Players", visible: :all)
    is_expected.to have_no_css("a.bulk-link[data-action]", visible: :all)
    is_expected.to have_no_css(".nav-tabs #bulk_menu_toggle", visible: :all)
  end

  it "renders no bar on a list without checkboxes" do
    RailsAdminNext.config(Player) { list { checkboxes false } }
    FactoryBot.create_list(:player, 3)
    visit index_path(model_name: "player")

    is_expected.to have_no_css(".selection-bar", visible: :all)
  end

  describe "in the browser", js: true do
    after { page.current_window.resize_to(1024, 768) }

    # At this height the second batch's frame stays beyond the one-viewport
    # look-ahead, so exactly one batch is loaded until the page scrolls.
    def short_window = page.current_window.resize_to(1024, 400)

    def header = find("#bulk_form input.toggle")

    def bar = find("#bulk_form .selection-bar")

    def row_boxes = all("tbody#list_rows input[name='bulk_ids[]']")

    def checked_rows = all("tbody#list_rows input[name='bulk_ids[]']:checked")

    def announcement = find("#bulk_form .selection-announcement[role='status']", visible: :all)

    def indeterminate? = page.evaluate_script("document.querySelector('#bulk_form input.toggle').indeterminate")

    def scroll_to_bottom = page.execute_script("window.scrollTo(0, document.documentElement.scrollHeight)")

    def scroll_until(selector, **)
      page.document.synchronize(10) do
        scroll_to_bottom
        raise Capybara::ExpectationNotMet, "never found #{selector}" unless page.has_css?(selector, wait: 0, **)
      end
    end

    def visit_one_batch
      short_window
      visit index_path(model_name: "player")
      is_expected.to have_css("tbody#list_rows tr", count: 20)
    end

    def open_bulk_menu
      find("button#bulk_menu_toggle").click
      is_expected.to have_css("#bulk_menu:popover-open")
    end

    context "with 300 players" do
      before { FactoryBot.create_list(:player, 300) }

      it "hides the bar until a row is ticked and counts the ticked rows", :aggregate_failures do
        visit_one_batch
        is_expected.to have_no_css(".selection-bar", visible: :visible)

        row_boxes[0].check
        expect(bar).to have_css(".selection-count", text: "1 selected")
        expect(bar).to have_button("Selected items")
        row_boxes[1].check
        expect(bar).to have_css(".selection-count", text: "2 selected")
      end

      it "ticks and unticks every loaded row from the header", :aggregate_failures do
        visit_one_batch
        header.check
        expect(checked_rows.size).to eq 20
        expect(bar).to have_css(".selection-count", text: "20 selected")

        header.uncheck
        expect(checked_rows).to be_empty
        is_expected.to have_no_css(".selection-bar", visible: :visible)
      end

      it "shows the header as mixed while only some rows are ticked", :aggregate_failures do
        visit_one_batch
        row_boxes[0].check
        expect(bar).to have_css(".selection-count", text: "1 selected")
        expect(indeterminate?).to be true

        header.check
        expect(bar).to have_css(".selection-count", text: "20 selected")
        expect(header).to be_checked
        expect(indeterminate?).to be false
      end

      it "clears the selection and hands focus to the header without scrolling", :aggregate_failures do
        visit_one_batch
        row_boxes[0].check
        row_boxes[1].check
        page.execute_script("window.scrollTo(0, 200)")
        scroll_y = page.evaluate_script("window.scrollY")

        bar.click_button("Clear selection")
        is_expected.to have_no_css(".selection-bar", visible: :visible)
        expect(checked_rows).to be_empty
        expect(header).not_to be_checked
        expect(indeterminate?).to be false
        expect(page.evaluate_script("document.activeElement === document.querySelector('#bulk_form input.toggle')")).to be true
        expect(page.evaluate_script("window.scrollY")).to eq scroll_y
      end

      it "keeps the tick on a row that a later batch delivers again", :aggregate_failures do
        visit_one_batch
        ticked = row_boxes.first.tap(&:check).value
        # Newer records shift the second batch back onto the ticked row.
        FactoryBot.create_list(:player, 20)
        scroll_until("tbody#list_rows tr", minimum: 40)

        expect(all("tbody#list_rows input[name='bulk_ids[]'][value='#{ticked}']").map(&:checked?)).to eq [true]
        expect(bar).to have_css(".selection-count", text: "1 selected")
      end

      it "ticks the rows of a new batch while the header is ticked" do
        visit_one_batch
        header.check
        expect(bar).to have_css(".selection-count", text: "20 selected")

        scroll_until("tbody#list_rows tr", minimum: 40)
        expect(bar).to have_css(".selection-count", text: "40 selected")
      end

      it "leaves a new batch unticked while the header is mixed" do
        visit_one_batch
        row_boxes[0].check
        expect(bar).to have_css(".selection-count", text: "1 selected")

        scroll_until("tbody#list_rows tr", minimum: 40)
        expect(checked_rows.size).to eq 1
        expect(bar).to have_css(".selection-count", text: "1 selected")
      end

      it "keeps the bar under the navbar at a deep scroll", :aggregate_failures do
        visit_one_batch
        row_boxes[0].check
        scroll_until("tbody#list_rows tr", minimum: 40)
        scroll_to_bottom

        edges = page.evaluate_script(<<~JS)
          (() => {
            const navbar = document.querySelector(".navbar").getBoundingClientRect();
            const bar = document.querySelector(".selection-bar").getBoundingClientRect();
            return {navbar: navbar.bottom, bar: bar.top, scrollY: window.scrollY};
          })()
        JS
        expect(edges["scrollY"]).to be > 500
        expect(edges["bar"]).to be_within(1).of(edges["navbar"])
      end

      it "scrolls a focused row out from under the bar", :aggregate_failures do
        visit_one_batch
        row_boxes[0].check
        scroll_until("tbody#list_rows tr", minimum: 40)
        target = row_boxes[25]
        # Park the row's checkbox just below the navbar, where the pinned bar covers it.
        page.execute_script(<<~JS, target)
          const navbar = document.querySelector(".navbar").getBoundingClientRect().bottom;
          window.scrollBy(0, arguments[0].getBoundingClientRect().top - navbar - 4);
        JS
        covered = page.evaluate_script("arguments[0].getBoundingClientRect().top < document.querySelector('.selection-bar').getBoundingClientRect().bottom", target)
        expect(covered).to be true

        page.execute_script("arguments[0].focus()", target)
        edges = page.evaluate_script(<<~JS, target)
          ({bar: document.querySelector(".selection-bar").getBoundingClientRect().bottom, box: arguments[0].getBoundingClientRect().top})
        JS
        expect(edges["box"]).to be >= edges["bar"]
      end

      it "keeps the bar and the announcements in place over Back", :aggregate_failures do
        visit_one_batch
        row_boxes[0].check
        row_boxes[1].check
        expect(bar).to have_css(".selection-count", text: "2 selected")

        find("tbody#list_rows tr:first-child td.links a[href$='/player/#{Player.order(id: :desc).first.id}']").click
        is_expected.to have_no_css("tbody#list_rows")
        page.go_back

        expect(bar).to have_css(".selection-count", text: "2 selected")
      end

      describe "announcements" do
        it "is rendered empty and hidden while nothing is ticked", :aggregate_failures do
          visit_one_batch
          expect(announcement.text(:all)).to eq ""
          expect(announcement[:class]).to include("visually-hidden")
        end

        it "announces a change of scope, not every tick", :aggregate_failures do
          visit_one_batch
          row_boxes[0].check
          is_expected.to have_css(".selection-announcement", exact_text: "1 selected", visible: :all)
          expect(page.evaluate_script("document.activeElement === arguments[0]", row_boxes[0])).to be true

          row_boxes[1].check
          expect(bar).to have_css(".selection-count", text: "2 selected")
          expect(announcement.text(:all)).to eq "1 selected"

          header.check
          is_expected.to have_css(".selection-announcement", exact_text: "All 20 loaded rows selected", visible: :all)

          bar.click_button("Clear selection")
          is_expected.to have_css(".selection-announcement", exact_text: "Selection cleared", visible: :all)
        end
      end
    end

    it "fits the count and the menu toggle on one line at phone width, under the scroll padding", :aggregate_failures do
      FactoryBot.create_list(:player, 3)
      page.current_window.resize_to(375, 700)
      visit index_path(model_name: "player")
      row_boxes[0].check
      expect(bar).to have_css(".selection-count", text: "1 selected")

      geometry = page.evaluate_script(<<~JS)
        (() => {
          const bar = document.querySelector(".selection-bar").getBoundingClientRect();
          const count = document.querySelector(".selection-count").getBoundingClientRect();
          const toggle = document.getElementById("bulk_menu_toggle").getBoundingClientRect();
          // Where the bar's bottom sits once it is pinned under the navbar.
          const pinnedBottom = document.querySelector(".navbar").getBoundingClientRect().bottom + bar.height;
          const padding = parseFloat(getComputedStyle(document.documentElement).scrollPaddingTop);
          return {barRight: bar.right, pinnedBottom, padding, viewport: document.documentElement.clientWidth, countTop: count.top, countBottom: count.bottom, toggleTop: toggle.top, toggleBottom: toggle.bottom};
        })()
      JS
      expect(geometry["padding"]).to be >= geometry["pinnedBottom"]
      expect(geometry["barRight"]).to be <= geometry["viewport"]
      expect(geometry["toggleTop"]).to be < geometry["countBottom"]
      expect(geometry["countTop"]).to be < geometry["toggleBottom"]
    end

    it "stays in place while a wide table scrolls sideways" do
      FactoryBot.create_list(:team, 3)
      page.current_window.resize_to(700, 700)
      visit index_path(model_name: "team")
      first("tbody#list_rows input[name='bulk_ids[]']").check
      expect(bar).to have_css(".selection-count", text: "1 selected")

      left = page.evaluate_script("document.querySelector('.selection-bar').getBoundingClientRect().left")
      page.execute_script("const s = document.getElementById('sidescroll'); s.scrollLeft = s.scrollWidth")
      expect(page.evaluate_script("document.getElementById('sidescroll').scrollLeft")).to be > 0
      expect(page.evaluate_script("document.querySelector('.selection-bar').getBoundingClientRect().left")).to eq left
    end

    it "reaches the delete confirmation for the ticked rows from the bar's menu", :aggregate_failures do
      players = FactoryBot.create_list(:player, 3)
      visit index_path(model_name: "player")

      find("input[name='bulk_ids[]'][value='#{players[0].id}']").check
      find("input[name='bulk_ids[]'][value='#{players[1].id}']").check
      open_bulk_menu
      find("#bulk_menu .bulk-link", text: "Delete selected Players").click

      is_expected.to have_content "The following objects will be deleted"
      is_expected.to have_content players[0].name
      is_expected.to have_content players[1].name
      is_expected.to have_no_content players[2].name
    end
  end
end
