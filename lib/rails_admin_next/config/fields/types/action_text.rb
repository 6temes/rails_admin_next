# frozen_string_literal: true

require "rails_admin_next/config/fields/types/text"

module RailsAdminNext
  module Config
    module Fields
      module Types
        class ActionText < Text
          # Register field type for the type loader
          RailsAdminNext::Config::Fields::Types.register(self)

          register_instance_option :partial do
            :form_action_text
          end

          # Action Text renders saved content inside a trix-content div whichever editor is in
          # use, and Lexxy's content styles apply only under .lexxy-content.
          register_instance_option :pretty_value do
            content = formatted_value.presence
            if content && RailsAdminNext::ActionTextEditor.current == :lexxy
              bindings[:view].tag.div(content, class: "lexxy-content")
            else
              content || " - "
            end
          end

          register_instance_option :export_value do
            formatted_value.presence || " - "
          end
        end
      end
    end
  end
end
