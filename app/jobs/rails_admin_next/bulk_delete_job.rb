# frozen_string_literal: true

module RailsAdminNext
  # Destroys one slice of a confirmed bulk delete. The request already decided authorization,
  # since the adapters need the live controller; this job only walks the keys it was given.
  class BulkDeleteJob < ActiveJob::Base
    # Often enough for a banner that polls every two seconds, rarely enough to keep cache
    # writes far below record destroys.
    REPORT_EVERY = 100
    REPORT_INTERVAL = 30.seconds

    def perform(model_name, keys, progress_id, slice_index, whodunnit = nil)
      # A backend retry resumes from this slice's own entry, so records an earlier attempt
      # destroyed stay counted as deleted instead of turning up as already gone.
      counts = BulkDeletion::Progress.slice_counts(progress_id, slice_index) || BulkDeletion::Counts.zero
      report = ->(state) { BulkDeletion::Progress.write_slice(progress_id, slice_index, counts, state:) }
      report.call(:running)
      reported_at = Time.current

      attributed(whodunnit) do
        BulkDeletion.new(AbstractModel.new(model_name), keys).destroy(start: counts, progress: lambda { |latest|
          counts = latest.dup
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

    # PaperTrail writes each version from the model callback, reading the whodunnit the
    # request had; the auditing adapter's own delete_object needs a controller and is not run.
    def attributed(whodunnit, &)
      return yield unless whodunnit && defined?(::PaperTrail)

      ::PaperTrail.request(whodunnit:, &)
    end
  end
end
