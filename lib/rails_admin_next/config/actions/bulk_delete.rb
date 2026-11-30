# frozen_string_literal: true

module RailsAdminNext
  module Config
    module Actions
      class BulkDelete < RailsAdminNext::Config::Actions::Base
        RailsAdminNext::Config::Actions.register(self)

        register_instance_option :collection do
          true
        end

        register_instance_option :http_methods do
          %i[post delete]
        end

        # Above this many records an explicit selection's confirmation states the count instead of
        # listing each one.
        LIST_LIMIT = 100

        register_instance_option :controller do
          proc do
            destroyable = ->(object) { @authorization_adapter.nil? || @authorization_adapter.authorized?(@action.authorization_key, @abstract_model, object) }
            labelled = ->(count) { pluralize(count, @model_config.label, plural: @model_config.label_plural) }
            nothing_left = -> { redirect_to back_or_index, notice: t("admin.flash.bulk_delete_nothing_left") }
            # An all-matching confirmation names its set by digest, so a set that changed before
            # the submit is confirmed again rather than deleted.
            confirm_all_matching = lambda do |keys, status: :ok|
              @count = keys.size
              @confirmed_digest = RailsAdminNext::BulkDeletion.digest(@abstract_model, keys)
              render @action.template_name, status:
            end

            if request.post? # BULK DELETE
              if all_matching?
                keys = RailsAdminNext::BulkDeletion.keys(list_entries(@model_config, :destroy))
                next nothing_left.call if keys.empty?

                confirm_all_matching.call(keys)
              else
                @objects = list_entries(@model_config, :destroy).select(&destroyable)
                next nothing_left.call if @objects.empty?

                @count = @objects.size if @objects.size > LIST_LIMIT
                render @action.template_name
              end

            elsif request.delete? # BULK DESTROY
              # Neither flag nor ids selects nothing: the list relation would otherwise widen to
              # the first page, or with params[:all] to every record.
              next nothing_left.call unless all_matching? || params[:bulk_ids].present?

              keys = RailsAdminNext::BulkDeletion.keys(list_entries(@model_config, :destroy))
              next nothing_left.call if keys.empty?

              if all_matching? && RailsAdminNext::BulkDeletion.digest(@abstract_model, keys) != params[:confirmed_digest]
                flash.now[:notice] = t("admin.flash.bulk_delete_changed")
                next confirm_all_matching.call(keys, status: :unprocessable_content)
              end

              # Audited inside the walk, so an error that escapes it still leaves a history row
              # for each record already destroyed.
              audit = ->(object) { @auditing_adapter&.delete_object(object, @abstract_model, _current_user) }
              counts = RailsAdminNext::BulkDeletion.new(@abstract_model, keys).destroy(authorize: destroyable, audit:)

              next nothing_left.call if counts.deleted.zero? && counts.failed.zero?

              flash[:success] = t("admin.flash.successful", name: labelled.call(counts.deleted), action: t("admin.actions.delete.done")) unless counts.deleted.zero?
              flash[:error] = t("admin.flash.error", name: labelled.call(counts.failed), action: t("admin.actions.delete.done")) unless counts.failed.zero?
              redirect_to back_or_index
            end
          end
        end

        register_instance_option :all_matching? do
          true
        end

        register_instance_option :authorization_key do
          :destroy
        end

        register_instance_option :bulkable? do
          true
        end
      end
    end
  end
end
