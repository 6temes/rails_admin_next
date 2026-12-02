# frozen_string_literal: true

require "spec_helper"

RSpec.describe RailsAdminNext::ActionTextEditor do
  describe ".current" do
    it "is nil when Action Text is not loaded" do
      hide_const "ActionText::Engine"
      expect(described_class.current).to be_nil
    end

    context "on Rails 8.1, which has no editor setting" do
      let(:lexxy_config) { ActiveSupport::OrderedOptions.new }

      before do
        allow(ActionText::RichText).to receive(:respond_to?).and_call_original
        allow(ActionText::RichText).to receive(:respond_to?).with(:editor).and_return(false)
        allow(Rails.application.config).to receive(:lexxy).and_return(lexxy_config)
      end

      def with_lexxy(override:)
        stub_const "Lexxy::Engine", Class.new
        lexxy_config.override_action_text_defaults = override
      end

      it "is trix when the lexxy gem is not loaded" do
        hide_const "Lexxy::Engine"
        expect(described_class.current).to eq :trix
      end

      it "is lexxy when the lexxy gem overrides Action Text" do
        with_lexxy override: true
        expect(described_class.current).to eq :lexxy
      end

      it "is trix when the lexxy gem leaves Action Text alone" do
        with_lexxy override: false
        expect(described_class.current).to eq :trix
      end

      it "follows a flag changed after the first call" do
        with_lexxy override: true
        described_class.current
        lexxy_config.override_action_text_defaults = false
        expect(described_class.current).to eq :trix
      end
    end

    context "on Rails 8.2, which reads the editor setting" do
      def configure_editor(name)
        allow(ActionText::RichText).to receive(:editor).and_return(name && double(editor_name: name))
      end

      it "is the configured editor without the lexxy gem" do
        hide_const "Lexxy::Engine"
        configure_editor "lexxy"
        expect(described_class.current).to eq :lexxy
      end

      it "is the configured editor when the lexxy gem would override Action Text" do
        stub_const "Lexxy::Engine", Class.new
        allow(Rails.application.config).to receive(:lexxy).and_return(ActiveSupport::OrderedOptions.new.merge!(override_action_text_defaults: true))
        configure_editor "trix"
        expect(described_class.current).to eq :trix
      end

      it "is nil when no editor is configured" do
        configure_editor nil
        expect(described_class.current).to be_nil
      end
    end
  end

  describe ".assets" do
    it "lists Trix's stylesheet and modules", :aggregate_failures do
      assets = described_class.assets(:trix)
      expect(assets.stylesheet).to eq "trix"
      expect(assets.modules).to eq %w[trix @rails/actiontext]
      expect(assets.entry_point).to eq "trix"
    end

    it "lists Lexxy's stylesheet and module", :aggregate_failures do
      assets = described_class.assets(:lexxy)
      expect(assets.stylesheet).to eq "lexxy"
      expect(assets.modules).to eq %w[lexxy]
      expect(assets.entry_point).to eq "lexxy"
    end

    it "names an editor it has no assets for" do
      expect { described_class.assets(:tinymce) }.to raise_error(ArgumentError, /tinymce/)
    end
  end
end
