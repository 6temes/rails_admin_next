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

  it "renders a disabled all-matching fieldset holding the flag and the list's filter", :aggregate_failures do
    FactoryBot.create_list(:player, 25)
    visit index_path(model_name: "player", query: "", sort: "name", sort_reverse: "true", f: {name: {"1" => {o: "like", v: "a"}}})

    fieldset = find("#bulk_form .selection-bar fieldset.all-matching[disabled][hidden]", visible: :all)
    fields = fieldset.all("input[type=hidden]", visible: :all).to_h { [it[:name], it[:value]] }
    expect(fields).to eq("all_matching" => "true", "query" => "", "sort" => "name", "sort_reverse" => "true", "f[name][1][o]" => "like", "f[name][1][v]" => "a")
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

    def all_matching_fieldset = find("#bulk_form fieldset.all-matching", visible: :all)

    def visible_menu_items = all("#bulk_menu .bulk-link").map(&:text)

    def focused?(selector) = page.evaluate_script("document.activeElement === document.querySelector(arguments[0])", selector)

    def bulk_requests
      @bulk_requests ||= []
    end

    def capture_bulk_requests
      @subscriber = ActiveSupport::Notifications.subscribe("process_action.action_controller") do |*, payload|
        bulk_requests << payload[:params] if payload[:action] == "bulk_action"
      end
    end

    after { ActiveSupport::Notifications.unsubscribe(@subscriber) if @subscriber }

    # The bar, its count, its menu toggle and the given text, plus the scroll padding that
    # keeps focus clear of the bar.
    def bar_geometry(text_selector)
      page.evaluate_script(<<~JS, text_selector)
        (() => {
          const rect = (selector) => document.querySelector(selector).getBoundingClientRect();
          const bar = rect(".selection-bar");
          const count = rect(".selection-count");
          const toggle = rect("#bulk_menu_toggle");
          const text = rect(arguments[0]);
          return {barTop: bar.top, barBottom: bar.bottom, barRight: bar.right, countTop: count.top, countBottom: count.bottom,
            toggleTop: toggle.top, toggleBottom: toggle.bottom, textBottom: text.bottom, navbar: rect(".navbar").bottom,
            padding: parseFloat(getComputedStyle(document.documentElement).scrollPaddingTop),
            viewport: document.documentElement.clientWidth};
        })()
      JS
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
        expect(bar).to have_css(".selection-count", text: "20 loaded rows selected")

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
        expect(bar).to have_css(".selection-count", text: "20 loaded rows selected")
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
        expect(bar).to have_css(".selection-count", text: "20 loaded rows selected")

        scroll_until("tbody#list_rows tr", minimum: 40)
        expect(bar).to have_css(".selection-count", text: "40 loaded rows selected")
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

      describe "every matching record" do
        def select_all_matching
          header.check
          bar.click_button("Select all 300 matching players")
          expect(bar).to have_css(".selection-all-matching", text: "All 300 matching players are selected")
        end

        it "offers every match once the last loaded row is ticked", :aggregate_failures do
          visit_one_batch
          # Clicked in place: Capybara's check scrolls each box into view, which loads the next batch.
          tick = ->(range) { page.execute_script("[...document.querySelectorAll(\"tbody#list_rows input[name='bulk_ids[]']\")].slice(#{range.begin}, #{range.end + 1}).forEach((box) => box.click())") }
          tick.call(0..18)
          expect(bar).to have_css(".selection-count", text: "19 selected")
          expect(bar).to have_no_button(/Select all/)

          tick.call(19..19)
          expect(bar).to have_css(".selection-count", text: "20 loaded rows selected")
          expect(bar).to have_button("Select all 300 matching players")
        end

        it "selects every match, restricts the menu and focuses its toggle", :aggregate_failures do
          visit_one_batch
          select_all_matching

          expect(bar).to have_no_css(".selection-count", visible: :visible)
          expect(bar).to have_no_button(/Select all/)
          expect(all_matching_fieldset).not_to be_disabled
          expect(focused?("#bulk_menu_toggle")).to be true
          open_bulk_menu
          expect(visible_menu_items).to contain_exactly("Export selected Players", "Delete selected Players")
        end

        it "ticks the rows of the next batch" do
          visit_one_batch
          select_all_matching
          scroll_until("tbody#list_rows tr", minimum: 40)

          expect(row_boxes.map(&:checked?)).to all(be true)
        end

        it "returns to an explicit selection of the rows still ticked on an untick", :aggregate_failures do
          visit_one_batch
          select_all_matching
          scroll_until("tbody#list_rows tr", minimum: 40)
          row_boxes[3].uncheck
          # Unticking scrolls the row into view, which can load another batch: the count is of rows loaded by then.
          page.document.synchronize do
            first_forty = row_boxes.first(40).map(&:checked?)
            raise Capybara::ExpectationNotMet unless first_forty.count(false) == 1 && bar.find(".selection-count").text == "#{checked_rows.size} selected"
          end
          expect(bar).to have_no_css(".selection-all-matching", visible: :visible)
          expect(all_matching_fieldset).to be_disabled
          expect(indeterminate?).to be true
        end

        it "ends with Clear selection or an untick of the header", :aggregate_failures do
          visit_one_batch
          select_all_matching
          bar.click_button("Clear selection")
          is_expected.to have_no_css(".selection-bar", visible: :visible)
          expect(all_matching_fieldset).to be_disabled
          expect(checked_rows).to be_empty

          select_all_matching
          header.uncheck
          is_expected.to have_no_css(".selection-bar", visible: :visible)
          expect(all_matching_fieldset).to be_disabled
          expect(checked_rows).to be_empty
        end

        it "posts the flag and the filter without the ticked ids", :aggregate_failures do
          capture_bulk_requests
          short_window
          visit index_path(model_name: "player", query: "a")
          is_expected.to have_css("tbody#list_rows tr", count: 20)
          header.check
          bar.find("button.selection-offer").click

          open_bulk_menu
          find("#bulk_menu .bulk-link", text: "Export selected Players").click
          is_expected.to have_css("form.main[action*='/export']")

          expect(bulk_requests.sole).to include("all_matching" => "true", "bulk_action" => "export", "query" => "a")
          expect(bulk_requests.sole).not_to have_key("bulk_ids")
        end

        it "posts the ticked ids and no flag after returning to an explicit selection", :aggregate_failures do
          capture_bulk_requests
          visit_one_batch
          select_all_matching
          row_boxes[0].uncheck
          expect(bar).to have_css(".selection-count", text: "19 selected")

          open_bulk_menu
          find("#bulk_menu .bulk-link", text: "Export selected Players").click
          is_expected.to have_css("form.main[action*='/export']")

          expect(bulk_requests.sole["bulk_ids"].size).to eq 19
          expect(bulk_requests.sole).not_to have_key("all_matching")
        end

        it "keeps the all-matching state with enabled rows after Back from the action's page", :aggregate_failures do
          visit_one_batch
          select_all_matching
          open_bulk_menu
          find("#bulk_menu .bulk-link", text: "Export selected Players").click
          is_expected.to have_css("form.main[action*='/export']")
          page.go_back

          expect(bar).to have_css(".selection-all-matching", text: "All 300 matching players are selected")
          expect(all_matching_fieldset).not_to be_disabled
          expect(row_boxes.map(&:checked?)).to all(be true)
          expect(row_boxes.map(&:disabled?)).to all(be false)
        end

        it "announces every match and the return to an explicit selection" do
          visit_one_batch
          select_all_matching
          is_expected.to have_css(".selection-announcement", exact_text: "All 300 matching players are selected", visible: :all)

          row_boxes[0].uncheck
          is_expected.to have_css(".selection-announcement", exact_text: "19 selected", visible: :all)
        end

        it "fits the short offer on one extra line at phone width, with the bar under the scroll padding", :aggregate_failures do
          page.current_window.resize_to(375, 500)
          visit index_path(model_name: "player")
          is_expected.to have_css("tbody#list_rows tr", minimum: 20)
          is_expected.to have_css(".list-batch:not([busy]) > .list-batch-status")
          # Clicked in place: Capybara scrolls the header into view first, and on a phone the
          # smooth scroll can carry the click past it.
          page.execute_script("document.querySelector('#bulk_form input.toggle').click()")
          expect(bar).to have_css(".selection-offer[aria-label='Select all 300 matching players']", exact_text: "Select all 300 matches")
          offer = bar_geometry(".selection-offer")
          line = page.evaluate_script(<<~JS)
            (() => {
              const rect = (selector) => document.querySelector(selector).getBoundingClientRect();
              const bar = document.querySelector(".selection-bar");
              const style = getComputedStyle(bar);
              return {clearTop: rect(".selection-clear").top, offerLeft: rect(".selection-offer").left, offerWidth: rect(".selection-offer").width,
                barLeft: rect(".selection-bar").left + parseFloat(style.paddingLeft),
                barWidth: bar.clientWidth - parseFloat(style.paddingLeft) - parseFloat(style.paddingRight)};
            })()
          JS
          expect(line["clearTop"]).to be < offer["toggleBottom"]
          expect(line["offerLeft"]).to be_within(1).of(line["barLeft"])
          expect(line["offerWidth"]).to be_within(1).of(line["barWidth"])

          bar.find(".selection-offer").click
          expect(bar).to have_css(".selection-all-matching", text: "All 300 matching players are selected")
          selected = bar_geometry(".selection-all-matching")

          [offer, selected].each do |geometry|
            expect(geometry["toggleTop"] - geometry["barTop"]).to be < 12
            expect(geometry["barBottom"] - geometry["barTop"]).to be <= geometry["padding"] - geometry["navbar"]
            expect(geometry["textBottom"]).to be <= geometry["barBottom"]
            expect(geometry["barRight"]).to be <= geometry["viewport"]
          end
        end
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

    context "with a host bulk action that has not opted in" do
      before do
        RailsAdminNext::Config::Actions.all
        RailsAdminNext::Config::Actions.collection :tag_players do
          bulkable true
          http_methods %i[post]
          controller { proc { head :ok } }
        end
        Rails.application.reload_routes!
        I18n.backend.store_translations(:en, admin: {actions: {tag_players: {bulk_link: "Tag selected %{model_label_plural}"}}})
        FactoryBot.create_list(:player, 25)
        visit_one_batch
      end

      def focused_item = page.evaluate_script("document.activeElement.textContent.trim()")

      it "lists it for an explicit selection only, and arrow keys skip it while hidden", :aggregate_failures do
        header.check
        open_bulk_menu
        expect(visible_menu_items).to include("Tag selected Players")
        find("button#bulk_menu_toggle").click
        is_expected.to have_no_css("#bulk_menu:popover-open")

        bar.click_button("Select all 25 matching players")
        open_bulk_menu
        expect(visible_menu_items).to contain_exactly("Export selected Players", "Delete selected Players")
        expect(focused_item).to eq visible_menu_items.first
        3.times do
          page.send_keys(:down)
          expect(visible_menu_items).to include(focused_item)
        end
        page.send_keys(:escape)
        is_expected.to have_no_css("#bulk_menu:popover-open")

        row_boxes.first.uncheck
        open_bulk_menu
        expect(visible_menu_items).to include("Tag selected Players")
      end
    end

    it "offers every match without a number on a limited_pagination list", :aggregate_failures do
      RailsAdminNext.config(Player) { list { limited_pagination true } }
      FactoryBot.create_list(:player, 25)
      visit_one_batch

      header.check
      expect(bar).to have_button(exact_text: "Select all matching players")
      bar.click_button("Select all matching players")
      expect(bar).to have_css(".selection-all-matching", exact_text: "All matching players are selected")
    end

    it "shows the count and no offer on a list that fits in one batch", :aggregate_failures do
      FactoryBot.create_list(:player, 12)
      visit index_path(model_name: "player")
      is_expected.to have_css("tbody#list_rows tr", count: 12)

      header.check
      expect(bar).to have_css(".selection-count", exact_text: "12 selected")
      expect(bar).to have_no_button(/Select all/)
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
