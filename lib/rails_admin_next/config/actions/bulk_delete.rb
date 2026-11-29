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

        register_instance_option :controller do
          proc do
            destroyable = ->(object) { @authorization_adapter.nil? || @authorization_adapter.authorized?(@action.authorization_key, @abstract_model, object) }

            if request.post? # BULK DELETE
              @objects = list_entries(@model_config, :destroy).select(&destroyable)

              if @objects.blank?
                flash[:error] = t("admin.flash.error", name: pluralize(0, @model_config.label, plural: @model_config.label_plural), action: t("admin.actions.delete.done"))
                redirect_to index_path
              else
                render @action.template_name
              end

            elsif request.delete? # BULK DESTROY

              destroyed = nil
              not_destroyed = nil

              unless params[:bulk_ids].blank?
                @objects = list_entries(@model_config, :destroy)
                unless @objects.blank?
                  # Rescue per record: a restrict_with_exception association, a foreign key or a
                  # raising callback would otherwise abandon every record behind it in the batch.
                  # Audit inside the loop so any other raise still leaves a history row
                  # for each record already destroyed.
                  destroyed, not_destroyed = Array.wrap(@objects).partition do |object|
                    next false unless destroyable.call(object)

                    begin
                      object.destroy
                    rescue ActiveRecord::DeleteRestrictionError, ActiveRecord::InvalidForeignKey, ActiveRecord::RecordNotDestroyed
                      next false
                    end
                    next false unless object.destroyed?

                    @auditing_adapter&.delete_object(object, @abstract_model, _current_user)
                    true
                  end
                end
              end

              if destroyed.nil?
                flash[:error] = t("admin.flash.error", name: pluralize(0, @model_config.label, plural: @model_config.label_plural), action: t("admin.actions.delete.done"))
              else
                flash[:success] = t("admin.flash.successful", name: pluralize(destroyed.count, @model_config.label, plural: @model_config.label_plural), action: t("admin.actions.delete.done")) unless destroyed.empty?
                flash[:error] = t("admin.flash.error", name: pluralize(not_destroyed.count, @model_config.label, plural: @model_config.label_plural), action: t("admin.actions.delete.done")) unless not_destroyed.empty?
              end
              redirect_to back_or_index
            end
          end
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
