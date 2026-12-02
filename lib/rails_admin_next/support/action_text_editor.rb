# frozen_string_literal: true

module RailsAdminNext
  # Which Action Text editor the host's own rich_text_area renders, so the admin loads that
  # editor's assets and no other. Asked on every request, never at boot: the engine is set up
  # before the host's initializers, where the editor may be chosen.
  module ActionTextEditor
    Assets = Data.define(:stylesheet, :modules, :entry_point)

    ASSETS = {
      lexxy: Assets.new(stylesheet: "lexxy", modules: %w[lexxy], entry_point: "lexxy"),
      trix: Assets.new(stylesheet: "trix", modules: %w[trix @rails/actiontext], entry_point: "trix")
    }.freeze

    def self.current
      return unless defined?(::ActionText::Engine)

      if ::ActionText::RichText.respond_to?(:editor)
        ::ActionText::RichText.editor&.editor_name&.to_sym
      else
        rails_8_1_editor
      end
    end

    def self.assets(editor)
      ASSETS.fetch(editor) { raise ArgumentError, "rails_admin_next has no assets for the #{editor} Action Text editor" }
    end

    # Rails 8.1 has no editor setting. The lexxy gem replaces rich_text_area app-wide while its
    # override flag is on, which is the default.
    def self.rails_8_1_editor
      (defined?(::Lexxy::Engine) && Rails.application.config.lexxy.override_action_text_defaults) ? :lexxy : :trix
    end
    private_class_method :rails_8_1_editor
  end
end
