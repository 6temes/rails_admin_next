# frozen_string_literal: true

require "spec_helper"

if defined?(ActiveStorage)
  RSpec.describe RailsAdminNext::Config::Fields::Types::ActiveStorage do
    it_behaves_like "a generic field type", :string_field, :active_storage

    let(:record) { FactoryBot.create :field_test }
    let(:field) do
      RailsAdminNext.config("FieldTest").fields.detect do |f|
        f.name == :active_storage_asset
      end.with(object: record)
    end

    describe "#thumb_method" do
      it "returns corresponding value which is to be passed to image_processing" do
        expect(field.thumb_method).to eq(resize_to_limit: [100, 100])
      end
    end

    describe "#image?" do
      context "configured Mime::Types" do
        before { Mime::Type.register "image/webp", :webp }
        after { Mime::Type.unregister :webp }

        %w[jpg jpeg png gif svg webp].each do |image_type_ext|
          context "when attachment is a '#{image_type_ext}' file" do
            let(:record) { FactoryBot.create :field_test, active_storage_asset: {io: StringIO.new("dummy"), filename: "test.#{image_type_ext}"} }

            it "returns true" do
              expect(field.image?).to be_truthy
            end
          end
        end
      end

      context "when attachment is not an image" do
        let(:record) { FactoryBot.create :field_test, active_storage_asset: {io: StringIO.new("dummy"), filename: "test.txt", content_type: "text/plain"} }

        it "returns false" do
          expect(field.image?).to be_falsy
        end
      end

      context "when attachment is a PDF file" do
        let(:record) { FactoryBot.create :field_test, active_storage_asset: {io: StringIO.new("dummy"), filename: "test.pdf", content_type: "application/pdf"} }
        before { allow(ActiveStorage::Previewer::PopplerPDFPreviewer).to receive(:accept?).and_return(true) }

        it "returns true" do
          expect(field.image?).to be_truthy
        end
      end
    end

    describe "#resource_url" do
      context "when calling with thumb = false" do
        let(:record) { FactoryBot.create :field_test, active_storage_asset: {io: StringIO.new("dummy"), filename: "test.jpg", content_type: "image/jpeg"} }

        it "returns original url" do
          expect(field.resource_url).not_to match(/representations/)
        end
      end

      context "when attachment is an image" do
        let(:record) { FactoryBot.create :field_test, active_storage_asset: {io: StringIO.new("dummy"), filename: "test.jpg", content_type: "image/jpeg"} }

        it "returns variant's url" do
          expect(field.resource_url(true)).to match(/representations/)
        end
      end

      context "when attachment is not an image" do
        let(:record) { FactoryBot.create :field_test, active_storage_asset: {io: StringIO.new("dummy"), filename: "test.txt", content_type: "text/plain"} }

        it "returns original url" do
          expect(field.resource_url(true)).not_to match(/representations/)
        end
      end

      context "when attachment is a PDF file" do
        let(:record) { FactoryBot.create :field_test, active_storage_asset: {io: StringIO.new("dummy"), filename: "test.pdf", content_type: "application/pdf"} }
        before { allow(ActiveStorage::Previewer::PopplerPDFPreviewer).to receive(:accept?).and_return(true) }

        it "returns variant's url" do
          expect(field.resource_url(true)).to match(/representations/)
        end
      end
    end

    describe "#value" do
      context "when attachment exists" do
        let(:record) { FactoryBot.create :field_test, active_storage_asset: {io: StringIO.new("dummy"), filename: "test.jpg", content_type: "image/jpeg"} }

        it "returns attached object" do
          expect(field.value).to be_a(ActiveStorage::Attached::One)
        end
      end

      context "when attachment does not exist" do
        let(:record) { FactoryBot.create :field_test }

        it "returns nil" do
          expect(field.value).to be_nil
        end
      end

      context "when the attachment was never saved because the record failed validation" do
        let(:record) do
          FactoryBot.build(:field_test, string_field: "Invalid", active_storage_asset: {io: StringIO.new("dummy"), filename: "test.jpg", content_type: "image/jpeg"}).tap(&:save)
        end

        it "returns nil, so no blob URL is built for it" do
          expect(field.value).to be_nil
          expect(field.resource_url).to be_nil
          expect(field.discarded_upload?).to be true
        end
      end

      context "when the record failed validation with an already-uploaded blob attached" do
        let(:blob) { ActiveStorage::Blob.create_and_upload!(io: StringIO.new("dummy"), filename: "direct.jpg", content_type: "image/jpeg") }
        let(:record) { FactoryBot.build(:field_test, string_field: "Invalid", active_storage_asset: blob.signed_id).tap(&:save) }

        it "returns the attachment" do
          expect(field.resource_url).to include "direct.jpg"
          expect(field.discarded_upload?).to be false
        end
      end

      context "when an edit that replaced the stored file failed validation" do
        let(:record) do
          FactoryBot.create(:field_test, active_storage_asset: {io: StringIO.new("dummy"), filename: "stored.jpg", content_type: "image/jpeg"}).tap do
            it.update(string_field: "Invalid", active_storage_asset: {io: StringIO.new("dummy"), filename: "new.jpg", content_type: "image/jpeg"})
          end
        end

        it "returns the stored attachment, and reports the replacement as discarded" do
          expect(field.value).to be_a(ActiveStorage::Attached::One)
          expect(field.value.filename.to_s).to eq "stored.jpg"
          expect(field.resource_url).to include "stored.jpg"
          expect(field.discarded_upload?).to be true
        end

        it "leaves the submitted values, the errors and the pending replacement on the record" do
          field.value
          expect(record.string_field).to eq "Invalid"
          expect(record.errors).to be_present
          expect(record.active_storage_asset.filename.to_s).to eq "new.jpg"
        end
      end

      context "when a failed edit also submitted another record's id" do
        let(:other) { FactoryBot.create(:field_test, active_storage_asset: {io: StringIO.new("dummy"), filename: "other.jpg", content_type: "image/jpeg"}) }
        let(:record) do
          FactoryBot.create(:field_test, active_storage_asset: {io: StringIO.new("dummy"), filename: "stored.jpg", content_type: "image/jpeg"}).tap do
            it.update(id: other.id, string_field: "Invalid", active_storage_asset: {io: StringIO.new("dummy"), filename: "new.jpg", content_type: "image/jpeg"})
          end
        end

        it "returns the stored attachment of the record being edited" do
          expect(field.value.filename.to_s).to eq "stored.jpg"
        end
      end

      context "when an edit that added a file to a record without one failed validation" do
        let(:record) do
          FactoryBot.create(:field_test).tap do
            it.update(string_field: "Invalid", active_storage_asset: {io: StringIO.new("dummy"), filename: "new.jpg", content_type: "image/jpeg"})
          end
        end

        it "returns nil and reports the upload as discarded" do
          expect(field.value).to be_nil
          expect(field.resource_url).to be_nil
          expect(field.discarded_upload?).to be true
        end
      end

      context "when an edit that replaced the stored file with an already-uploaded blob failed validation" do
        let(:blob) { ActiveStorage::Blob.create_and_upload!(io: StringIO.new("dummy"), filename: "direct.jpg", content_type: "image/jpeg") }
        let(:record) do
          FactoryBot.create(:field_test, active_storage_asset: {io: StringIO.new("dummy"), filename: "stored.jpg", content_type: "image/jpeg"}).tap do
            it.update(string_field: "Invalid", active_storage_asset: blob.signed_id)
          end
        end

        it "returns the uploaded blob" do
          expect(field.resource_url).to include "direct.jpg"
          expect(field.discarded_upload?).to be false
        end
      end
    end

    describe "#discarded_upload?" do
      it "is false for a record without a file" do
        expect(field.discarded_upload?).to be false
      end

      context "when the record holds a stored file" do
        let(:record) { FactoryBot.create :field_test, active_storage_asset: {io: StringIO.new("dummy"), filename: "stored.jpg", content_type: "image/jpeg"} }

        it "is false" do
          expect(field.discarded_upload?).to be false
        end
      end
    end

    describe "#eager_load" do
      it "points to associations to be eager-loaded" do
        expect(field.eager_load).to eq({active_storage_asset_attachment: :blob})
      end
    end

    describe "#direct" do
      let(:view) { double }
      let(:field) do
        RailsAdminNext.config("FieldTest").fields.detect do |f|
          f.name == :active_storage_asset
        end.with(view: view)
      end
      before do
        allow(view).to receive_message_chain(:main_app, :rails_direct_uploads_url) { "http://www.example.com/rails/active_storage/direct_uploads" }
      end

      context "when false" do
        it "doesn't put the direct upload url in html_attributes" do
          expect(field.html_attributes[:data]&.[](:direct_upload_url)).to be_nil
        end
      end

      context "when true" do
        before do
          RailsAdminNext.config FieldTest do
            field(:active_storage_asset) { direct true }
          end
        end

        it "puts the direct upload url in html_attributes" do
          expect(field.html_attributes[:data]&.[](:direct_upload_url)).to eq "http://www.example.com/rails/active_storage/direct_uploads"
        end
      end
    end

    describe "#searchable" do
      it "is false" do
        expect(field.searchable).to be false
      end
    end

    describe "#sortable" do
      it "is false" do
        expect(field.sortable).to be false
      end
    end
  end
end
