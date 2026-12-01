# frozen_string_literal: true

require "spec_helper"

if defined?(ActionText)
  RSpec.describe RailsAdminNext::Config::Fields::Types::ActionText do
    it_behaves_like "a generic field type", :action_text_field

    it_behaves_like "a string-like field type", :action_text_field

    describe "saved content" do
      let(:configured) { RailsAdminNext.config(FieldTest).fields.detect { |f| f.name == :action_text_field } }
      let(:field) { configured.with(object:, view: ApplicationController.new.view_context) }
      # The CSV export binds only the object.
      let(:exported) { configured.with(object:) }
      let(:object) { FieldTest.new(action_text_field: "<p>Saved <strong>text</strong></p>") }

      def html(value) = Nokogiri::HTML.fragment(value.to_s)

      it "is wrapped in Lexxy's content class under Lexxy" do
        allow(RailsAdminNext::ActionTextEditor).to receive(:current).and_return(:lexxy)
        expect(html(field.pretty_value).at_css(".lexxy-content strong")&.text).to eq "text"
      end

      it "is rendered as Action Text renders it under Trix", :aggregate_failures do
        allow(RailsAdminNext::ActionTextEditor).to receive(:current).and_return(:trix)
        expect(field.pretty_value.to_s).to eq object.action_text_field.to_s
        expect(html(field.pretty_value).at_css(".lexxy-content")).to be_nil
      end

      it "exports the same content under either editor", :aggregate_failures do
        allow(RailsAdminNext::ActionTextEditor).to receive(:current).and_return(:lexxy)
        lexxy_export = exported.export_value.to_s
        allow(RailsAdminNext::ActionTextEditor).to receive(:current).and_return(:trix)
        expect(lexxy_export).to eq exported.export_value.to_s
        expect(lexxy_export).not_to include("lexxy-content")
      end

      it "keeps a host's export_value out of the page" do
        RailsAdminNext.config(FieldTest) { field(:action_text_field) { export_value { "Export only" } } }
        allow(RailsAdminNext::ActionTextEditor).to receive(:current).and_return(:trix)
        expect(field.pretty_value.to_s).to eq object.action_text_field.to_s
      end

      it "exports a host's pretty_value" do
        RailsAdminNext.config(FieldTest) { field(:action_text_field) { pretty_value { formatted_value.to_plain_text } } }
        allow(RailsAdminNext::ActionTextEditor).to receive(:current).and_return(:lexxy)
        expect(exported.export_value).to eq "Saved text"
      end

      context "when blank" do
        let(:object) { FieldTest.new }

        it "shows a dash under either editor", :aggregate_failures do
          %i[lexxy trix].each do |editor|
            allow(RailsAdminNext::ActionTextEditor).to receive(:current).and_return(editor)
            expect(field.pretty_value).to eq " - "
          end
        end
      end
    end
  end
end
