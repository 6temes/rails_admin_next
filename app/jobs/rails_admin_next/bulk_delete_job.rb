# frozen_string_literal: true

module RailsAdminNext
  # Destroys one slice of a confirmed bulk delete. The request already decided authorization,
  # since the adapters need the live controller; this job only walks the keys it was given.
  class BulkDeleteJob < ActiveJob::Base
    # What `audit_with` is evaluated against in a job: the submitting user and no request, so an
    # auditing adapter learns who deleted each record from the job rather than from a controller.
    AuditContext = Struct.new(:_current_user) do
      def auditing_adapter
        instance_eval(&RailsAdminNext::Config.audit_with)
        @auditing_adapter
      end
    end

    # Often enough for a banner that polls every two seconds, rarely enough to keep cache
    # writes far below record destroys.
    REPORT_EVERY = 100
    REPORT_INTERVAL = 30.seconds

    def perform(model_name, keys, progress_id, slice_index, whodunnit = nil, submitter = nil)
      # A backend retry resumes from this slice's own entry, so records an earlier attempt
      # destroyed stay counted as deleted instead of turning up as already gone.
      counts = BulkDeletion::Progress.slice_counts(progress_id, slice_index) || BulkDeletion::Counts.zero
      report = ->(state) { BulkDeletion::Progress.write_slice(progress_id, slice_index, counts, state:) }
      report.call(:running)
      reported_at = Time.current

      abstract_model = AbstractModel.new(model_name)
      user = locate(submitter)
      auditing_adapter = AuditContext.new(user).auditing_adapter
      audit = ->(record) { auditing_adapter&.delete_object(record, abstract_model, user) }

      attributed(whodunnit) do
        BulkDeletion.new(abstract_model, keys).destroy(audit:, start: counts, progress: lambda { |latest|
          counts = latest
          if (counts.done % REPORT_EVERY).zero? || reported_at < REPORT_INTERVAL.ago
            report.call(:running)
            reported_at = Time.current
          end
        })
      end
      report.call(:finished)
    rescue
      report&.call(:errored)
      raise
    end

    private

    # A user deleted since the request leaves the audit unattributed.
    def locate(submitter)
      gid = GlobalID.parse(submitter) if submitter.is_a?(String)
      gid ? GlobalID::Locator.locate_many([gid], ignore_missing: true).first : submitter
    end

    # PaperTrail writes each version from the model callback, reading the whodunnit the
    # request had.
    def attributed(whodunnit, &)
      return yield unless whodunnit && defined?(::PaperTrail)

      ::PaperTrail.request(whodunnit:, &)
    end
  end
end
