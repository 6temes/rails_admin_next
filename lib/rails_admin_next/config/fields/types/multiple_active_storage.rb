# frozen_string_literal: true

require "rails_admin_next/config/fields/types/multiple_file_upload"

module RailsAdminNext
  module Config
    module Fields
      module Types
        class MultipleActiveStorage < RailsAdminNext::Config::Fields::Types::MultipleFileUpload
          RailsAdminNext::Config::Fields::Types.register(self)

          class ActiveStorageAttachment < RailsAdminNext::Config::Fields::Types::MultipleFileUpload::AbstractAttachment
            register_instance_option :thumb_method do
              {resize_to_limit: [100, 100]}
            end

            register_instance_option :keep_value do
              value.signed_id
            end

            register_instance_option :delete_value do
              value.id
            end

            register_instance_option :image? do
              value && (value.representable? || value.content_type.match?(/^image/))
            end

            def resource_url(thumb = false)
              return nil unless value

              if thumb && value.representable?
                representation = value.representation(thumb_method)
                Rails.application.routes.url_helpers.rails_blob_representation_path(
                  representation.blob.signed_id, representation.variation.key, representation.blob.filename, only_path: true
                )
              else
                Rails.application.routes.url_helpers.rails_blob_path(value, only_path: true)
              end
            end
          end

          register_instance_option :attachment_class do
            ActiveStorageAttachment
          end

          register_instance_option :keep_method do
            method_name
          end

          register_instance_option :delete_method do
            "remove_#{name}" if bindings[:object].respond_to?("remove_#{name}")
          end

          register_instance_option :eager_load do
            {"#{name}_attachments": :blob}
          end

          register_instance_option :direct? do
            false
          end

          register_instance_option :html_attributes do
            {
              required: required? && attachments.empty?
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

          # Attachments of a record whose save failed were never stored and have no blob URL.
          def attachments
            super.reject { it.value.new_record? }
          end
        end
      end
    end
  end
end
