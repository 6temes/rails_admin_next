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
            # A background delete authorizes every record inside the request, so a set past the
            # limit would time out there; it is refused before anything is confirmed or enqueued.
            too_many_to_authorize = ->(keys) { @authorization_adapter && keys.size > @action.background_threshold && keys.size > @action.authorization_limit }
            refuse_too_many = lambda do |keys|
              flash[:error] = t("admin.flash.bulk_delete_too_many", name: labelled.call(keys.size), limit: @action.authorization_limit.to_fs(:delimited))
              redirect_to back_or_index
            end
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
                next refuse_too_many.call(keys) if too_many_to_authorize.call(keys)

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
              next refuse_too_many.call(keys) if too_many_to_authorize.call(keys)

              if keys.size > @action.background_threshold
                deletion = RailsAdminNext::BulkDeletion.new(@abstract_model, keys)
                kept, refused = @authorization_adapter ? deletion.authorized_keys(destroyable) : [keys, 0]
                if kept.empty?
                  flash[:error] = t("admin.flash.error", name: labelled.call(refused), action: t("admin.actions.delete.done"))
                  next redirect_to back_or_index
                end

                slices = RailsAdminNext::BulkDeletion.slices(kept)
                list_path = index_path(request.params.slice("query", "f", "scope", "sort", "sort_reverse")) if all_matching?
                progress_id = RailsAdminNext::BulkDeletion::Progress.start(model_name: @abstract_model.model_name, total: keys.size, refused:, slices: slices.size, list_path:)
                whodunnit = ::PaperTrail.request.whodunnit if defined?(::PaperTrail)
                # A record goes as its GlobalID string, which the job locates itself, so a user
                # deleted before a slice runs cannot fail that slice's argument deserialization.
                submitter = _current_user.respond_to?(:to_global_id) ? _current_user.to_global_id.to_s : _current_user
                jobs = slices.each_with_index.map { |slice, index| RailsAdminNext::BulkDeleteJob.new(@abstract_model.model_name, slice, progress_id, index, whodunnit, submitter) }
                ActiveJob.perform_all_later(jobs)
                # perform_all_later swallows a refused enqueue, and a slice that never runs never
                # writes its entry, so the banner would wait on it until the meta entry expires.
                jobs.each_with_index.reject { |job, _| job.successfully_enqueued? }.each do |_, index|
                  RailsAdminNext::BulkDeletion::Progress.write_slice(progress_id, index, RailsAdminNext::BulkDeletion::Counts.zero, state: :errored)
                end

                if RailsAdminNext::BulkDeletion::Progress.working_cache?
                  session[RailsAdminNext::BulkDeletion::Progress::SESSION_KEY] = [*session[RailsAdminNext::BulkDeletion::Progress::SESSION_KEY], progress_id]
                else
                  flash[:notice] = t("admin.flash.bulk_delete_background", name: labelled.call(keys.size))
                end
                next redirect_to back_or_index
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

        # A larger confirmed set is destroyed by background jobs; Float::INFINITY keeps every
        # delete in the request.
        register_instance_option :background_threshold do
          500
        end

        # The most records a background delete authorizes one by one in the request when the
        # host has an authorization adapter; Float::INFINITY lifts the cap.
        register_instance_option :authorization_limit do
          10_000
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
