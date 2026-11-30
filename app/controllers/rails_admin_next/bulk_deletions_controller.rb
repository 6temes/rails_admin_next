# frozen_string_literal: true

module RailsAdminNext
  # Answers the progress banner's polls. Session membership is the access rule: there is no
  # record to authorize against, so a host's verify_authorized check is told so.
  class BulkDeletionsController < ApplicationController
    def show
      skip_host_authorization_checks
      # A poll every two seconds must neither rewrite the session cookie nor keep a timed-out
      # session alive.
      request.session_options[:skip] = true

      if Array(session[BulkDeletion::Progress::SESSION_KEY]).include?(params[:id])
        render partial: "banner", locals: {id: params[:id], summary: BulkDeletion::Progress.summary(params[:id])}
      else
        render html: helpers.turbo_frame_tag(helpers.bulk_deletion_frame_id(params[:id]), class: "bulk-deletion")
      end
    end

    private

    # Pundit's and ActionPolicy's after_action verifications, which a host parent controller may run.
    def skip_host_authorization_checks
      %i[skip_authorization skip_policy_scope skip_verify_authorized! skip_verify_authorized_scoped!].each { send(it) if respond_to?(it, true) }
    end
  end
end
