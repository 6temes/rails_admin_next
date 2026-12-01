# frozen_string_literal: true

require "spec_helper"

if defined?(ActionText)
  RSpec.describe "ActionText field", type: :request, js: true do
    subject { page }

    before do
      RailsAdminNext.config FieldTest do
        edit do
          field :action_text_field
        end
      end
    end

    it "renders the Trix editor" do
      visit new_path(model_name: "field_test")
      is_expected.to have_selector("trix-toolbar")
    end
  end
end
