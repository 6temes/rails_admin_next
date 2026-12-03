# frozen_string_literal: true

require "spec_helper"

RSpec.describe "ActiveStorage field", type: :request, active_record: true do
  subject { page }
  let(:field_test) { FactoryBot.create :field_test }
  before(:each, :js) do
    # To suppress 'SQLite3::BusyException: database is locked' exception
    @original = page.driver.browser.url_blacklist # rubocop:disable Naming/InclusiveLanguage
    page.driver.browser.url_blacklist = [%r{/rails/active_storage/representations}] # rubocop:disable Naming/InclusiveLanguage
  end
  after(:each, :js) { page.driver.browser.url_blacklist = @original } # rubocop:disable Naming/InclusiveLanguage

  describe "direct upload", js: true do
    before do
      RailsAdminNext.config FieldTest do
        edit do
          field(:active_storage_asset) { direct true }
        end
      end
    end

    it "works" do
      visit edit_path(model_name: "field_test", id: field_test.id)
      attach_file "Active storage asset", file_path("test.jpg")
      expect_any_instance_of(ActiveStorage::DirectUploadsController).to receive(:create).and_call_original
      click_button "Save"
      expect(page).to have_content "Field test successfully updated"
      field_test.reload
      expect(field_test.active_storage_asset.filename).to eq "test.jpg"
    end
  end

  describe "a failed save with a file attached" do
    before do
      RailsAdminNext.config FieldTest do
        edit do
          field :string_field
          field(:active_storage_asset) { required true }
        end
      end
    end

    it "re-renders the form with the errors and asks for the file again" do
      visit new_path(model_name: "field_test")
      fill_in "String field", with: "Invalid"
      attach_file "Active storage asset", file_path("test.jpg")
      click_button "Save"
      is_expected.to have_content "Field test failed to be created"
      is_expected.to have_css "input[type=file][name='field_test[active_storage_asset]'][required]"
      is_expected.to have_content "The file you chose was not saved"
      expect(FieldTest.count).to eq 0
    end
  end

  describe "a failed edit of a record with a stored file" do
    before do
      RailsAdminNext.config FieldTest do
        edit do
          field :string_field
          field :active_storage_asset
        end
      end
      field_test.active_storage_asset.attach(io: File.open(file_path("test.jpg")), filename: "stored.jpg", content_type: "image/jpeg")
      visit edit_path(model_name: "field_test", id: field_test.id)
      fill_in "String field", with: "Invalid"
    end

    it "shows the stored file with its delete button and asks for the replacement again" do
      attach_file "Active storage asset", file_path("test.jpg")
      click_button "Save"
      is_expected.to have_content "Field test failed to be updated"
      is_expected.to have_css "a[href*='stored.jpg']"
      is_expected.to have_css ".btn-remove-image"
      is_expected.to have_content "The file you chose was not saved"
      expect(field_test.reload.active_storage_asset.filename.to_s).to eq "stored.jpg"
    end

    it "shows the stored file without the hint when no file was picked" do
      click_button "Save"
      is_expected.to have_content "Field test failed to be updated"
      is_expected.to have_css "a[href*='stored.jpg']"
      is_expected.to have_css ".btn-remove-image"
      is_expected.not_to have_content "The file you chose was not saved"
    end

    it "shows no hint on a freshly opened form" do
      is_expected.to have_css ".btn-remove-image"
      is_expected.not_to have_content "The file you chose was not saved"
    end
  end
end
