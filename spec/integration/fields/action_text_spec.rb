# frozen_string_literal: true

require "spec_helper"

# Runs against whichever editor the dummy app renders: Trix on the default legs, Lexxy on the leg
# that loads the lexxy gem. On Trix the dummy app's own entrypoint also imports the editor, as
# hosts did before the engine delivered it.
if defined?(ActionText)
  RSpec.describe "ActionText field", type: :request, js: true do
    subject { page }

    let(:lexxy) { defined?(Lexxy::Engine) }
    let(:editor) { lexxy ? "lexxy-editor" : "trix-editor" }
    let(:toolbar) { lexxy ? "lexxy-toolbar" : "trix-toolbar" }
    let(:editable) { lexxy ? "lexxy-editor [contenteditable]" : "trix-editor" }

    before do
      RailsAdminNext.config FieldTest do
        field :string_field
        field :action_text_field
      end
    end

    def type_rich_text(text, within: "body")
      find("#{within} #{editable}").click.send_keys(text)
    end

    def computed(selector, property)
      page.evaluate_script(<<~JS)
        (() => {
          const ctx = document.createElement('canvas').getContext('2d')
          ctx.fillStyle = getComputedStyle(document.querySelector(#{selector.to_json})).#{property}
          ctx.fillRect(0, 0, 1, 1)
          const d = ctx.getImageData(0, 0, 1, 1).data
          return `rgb(${d[0]}, ${d[1]}, ${d[2]})`
        })()
      JS
    end

    it "renders one working editor", :aggregate_failures do
      visit new_path(model_name: "field_test")
      is_expected.to have_css(editor)
      is_expected.to have_css(toolbar, count: 1)
      if lexxy
        requested = page.evaluate_script("performance.getEntriesByType('resource').map(entry => entry.name)")
        expect(requested.grep(/trix|actiontext/)).to be_empty
      end
    end

    it "saves typed text and shows it on the edit and show pages", :aggregate_failures do
      visit new_path(model_name: "field_test")
      type_rich_text "Rich text from the admin"
      click_button "Save"
      is_expected.to have_content "Field test successfully created"
      field_test = FieldTest.last
      expect(field_test.action_text_field.to_plain_text).to include "Rich text from the admin"

      visit edit_path(model_name: "field_test", id: field_test.id)
      expect(find(editable)).to have_text "Rich text from the admin"

      visit show_path(model_name: "field_test", id: field_test.id)
      is_expected.to have_content "Rich text from the admin"
      if lexxy
        # text-wrap: pretty on paragraphs comes from Lexxy's content stylesheet alone.
        is_expected.to have_css(".lexxy-content p", text: "Rich text from the admin")
        expect(page.evaluate_script("getComputedStyle(document.querySelector('.lexxy-content p')).textWrapStyle")).to eq "pretty"
      end
    end

    describe "in a modal form" do
      before do
        RailsAdminNext.config NestedFieldTest do
          field :field_test
        end
      end

      it "edits and saves rich text" do
        visit new_path(model_name: "nested_field_test")
        click_link "Add a new Field test"
        is_expected.to have_content "New Field test"
        type_rich_text "Rich text from a modal", within: "#modal"
        find("#modal .save-action").click
        is_expected.to have_css("option", text: /FieldTest #/, visible: false)
        expect(FieldTest.last.action_text_field.to_plain_text).to include "Rich text from a modal"
      end

      it "keeps typed rich text through a failed save", :aggregate_failures do
        visit new_path(model_name: "nested_field_test")
        click_link "Add a new Field test"
        is_expected.to have_content "New Field test"
        find("#modal #field_test_string_field").set("Invalid")
        type_rich_text "Rich text kept", within: "#modal"
        find("#modal .save-action").click
        is_expected.to have_css "#modal .text-danger"
        expect(find("#modal #{editable}")).to have_text "Rich text kept"

        find("#modal #field_test_string_field").set("Valid")
        find("#modal .save-action").click
        is_expected.to have_css("option", text: /FieldTest #/, visible: false)
        expect(FieldTest.last.action_text_field.to_plain_text).to include "Rich text kept"
      end
    end

    if defined?(Lexxy::Engine)
      it "follows the admin's colour scheme", :aggregate_failures do
        visit new_path(model_name: "field_test")
        light_surface = computed("lexxy-editor", "backgroundColor")
        expect(light_surface).to eq computed("body", "backgroundColor")
        expect(computed(".lexxy-editor__content", "color")).to eq computed("body", "color")

        RailsAdminNext.config.color_scheme = :dark
        visit new_path(model_name: "field_test")
        dark_surface = computed("lexxy-editor", "backgroundColor")
        expect(dark_surface).to eq computed("body", "backgroundColor")
        expect(computed(".lexxy-editor__content", "color")).to eq computed("body", "color")
        expect(dark_surface).not_to eq light_surface
      end
    else
      it "works for a host whose entrypoint imports no editor" do
        importmap = RailsAdminNext::Engine.importmap
        RailsAdminNext::Engine.importmap = Importmap::Map.new.draw(RailsAdminNext::Engine.root.join("config/importmap.rails_admin.rb"))
        visit new_path(model_name: "field_test")
        is_expected.to have_css("trix-toolbar", count: 1)
        type_rich_text "Typed without a host import"
        expect(find(editable)).to have_text "Typed without a host import"
      ensure
        RailsAdminNext::Engine.importmap = importmap
      end
    end
  end
end
