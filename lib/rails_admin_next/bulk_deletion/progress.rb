# frozen_string_literal: true

module RailsAdminNext
  class BulkDeletion
    # A background delete's progress in Rails.cache: one meta entry the request writes, and one
    # entry per slice that only that slice's job writes, so parallel slices never race.
    module Progress
      NAMESPACE = "rails_admin_next/bulk_deletions"
      EXPIRES_IN = 1.day
      # A slice that has written and then stays quiet this long has died with its process. Before
      # any slice writes, the same wait tells a long queue apart from a cache the jobs do not share.
      QUIET_LIMIT = 5.minutes
      SESSION_KEY = :rails_admin_next_bulk_deletions

      Summary = Data.define(:state, :model_name, :total, :done, :deleted, :failed, :gone, :list_path) do
        def self.unavailable = new(state: :unavailable, model_name: nil, total: 0, done: 0, deleted: 0, failed: 0, gone: 0, list_path: nil)

        def terminal? = state != :running
      end

      module_function

      # Decided by class: Rails wraps each request in a local cache, so a NullStore reads its own
      # write back within the request that wrote it.
      def working_cache?
        !Rails.cache.is_a?(ActiveSupport::Cache::NullStore)
      end

      def start(model_name:, total:, refused:, slices:, list_path:)
        id = SecureRandom.uuid
        Rails.cache.write(key(id), {model_name:, total:, refused:, slices:, list_path:, started_at: Time.current}, expires_in: EXPIRES_IN)
        id
      end

      def write_slice(id, index, counts, state:)
        Rails.cache.write(key(id, index), {**counts.to_h, state:, written_at: Time.current}, expires_in: EXPIRES_IN)
      end

      def slice_counts(id, index)
        entry = Rails.cache.read(key(id, index))
        Counts.new(**entry.slice(:deleted, :failed, :gone)) if entry
      end

      def summary(id)
        meta = Rails.cache.read(key(id))
        return Summary.unavailable unless meta

        entries = Rails.cache.read_multi(*Array.new(meta[:slices]) { key(id, it) }).values
        sum = ->(field) { entries.sum { it[field] } }
        Summary.new(state: state(meta, entries), model_name: meta[:model_name], total: meta[:total],
          done: meta[:refused] + sum.call(:deleted) + sum.call(:failed) + sum.call(:gone),
          deleted: sum.call(:deleted), failed: meta[:refused] + sum.call(:failed), gone: sum.call(:gone), list_path: meta[:list_path])
      end

      def key(id, index = nil)
        [NAMESPACE, id, index].compact.join("/")
      end

      # A slice with no entry yet is queued, not stalled.
      def state(meta, entries)
        quiet = ->(time) { time < QUIET_LIMIT.ago }
        return :unavailable if entries.empty? && quiet.call(meta[:started_at])
        return :finished if entries.size == meta[:slices] && entries.all? { it[:state] == :finished }
        return :stopped if entries.any? { it[:state] == :errored || (it[:state] != :finished && quiet.call(it[:written_at])) }

        :running
      end
    end
  end
end
