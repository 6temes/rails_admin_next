# frozen_string_literal: true

require "rails_admin_next/config/fields/types/file_upload"

module RailsAdminNext
  module Config
    module Fields
      module Types
        class ActiveStorage < RailsAdminNext::Config::Fields::Types::FileUpload
          RailsAdminNext::Config::Fields::Types.register(self)

          register_instance_option :thumb_method do
            {resize_to_limit: [100, 100]}
          end

          register_instance_option :delete_method do
            "remove_#{name}" if bindings[:object].respond_to?("remove_#{name}")
          end

          register_instance_option :image? do
            value && (value.representable? || value.content_type.match?(/^image/))
          end

          register_instance_option :eager_load do
            {"#{name}_attachment": :blob}
          end

          register_instance_option :direct? do
            false
          end

          register_instance_option :html_attributes do
            {
              required: required? && !value.present?
            }.merge(
              direct? && {data: {direct_upload_url: bindings[:view].main_app.rails_direct_uploads_url}} || {}
            )
          end

          register_instance_option :searchable do
            false
          end

          register_instance_option :sortable do
            false
          end

          def resource_url(thumb = false)
            attachment = value
            return nil unless attachment

            if thumb && attachment.representable?
              thumb = thumb_method if thumb == true
              representation = attachment.representation(thumb)
              Rails.application.routes.url_helpers.rails_blob_representation_path(
                representation.blob.signed_id, representation.variation.key, representation.blob.filename, only_path: true
              )
            else
              Rails.application.routes.url_helpers.rails_blob_path(attachment, only_path: true)
            end
          end

          def value
            attachment = pending_attachment
            return unless attachment&.attached?

            attachment.blob.persisted? ? attachment : stored_attachment
          end

          def discarded_upload?
            attachment = pending_attachment
            attachment&.attached? && !attachment.blob.persisted?
          end

          private

          def pending_attachment
            bindings[:object].safe_send(name)
          end

          def stored_attachment
            record = bindings[:object]
            return unless record.persisted?

            attachment = record.class.find(record.id_in_database).public_send(name)
            attachment if attachment.attached?
          end
        end
      end
    end
  end
end
