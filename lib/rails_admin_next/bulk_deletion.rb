# frozen_string_literal: true

require "digest"

module RailsAdminNext
  # The record walk behind a bulk delete, run by the request and by the background job alike.
  # The confirmed keys come from the reader's list relation; records reload through `unscoped`,
  # so a default_scope can neither hide nor reorder a confirmed record.
  class BulkDeletion
    CHUNK_SIZE = 1_000

    Counts = Struct.new(:deleted, :failed, :gone) do
      def self.zero = new(deleted: 0, failed: 0, gone: 0)

      def done = deleted + failed + gone
    end

    # A filter on a has_many association eager-loads a join that repeats a record once per
    # matching associated row, so the keys are of distinct records.
    def self.keys(relation)
      model = relation.model
      keys = relation.unscope(:order)
      keys = keys.eager_loading? ? keys.distinct : keys.unscope(:includes)
      keys.pluck(*Array(model.primary_key).map { model.arel_table[it] }).sort.reverse
    end

    # JSON keeps the serialization unambiguous: [1, 23] and [12, 3] digest differently.
    def self.digest(abstract_model, keys)
      Digest::SHA256.hexdigest(JSON.generate(keys.map { abstract_model.format_id(it).to_s }.sort))
    end

    def initialize(abstract_model, keys)
      @model = abstract_model.model
      @keys = keys
    end

    # Walks the keys after the ones `start` already counted, so a retried walk keeps an earlier
    # attempt's counts instead of finding its records gone.
    def destroy(authorize: nil, audit: nil, progress: nil, start: Counts.zero)
      counts = start.dup
      each_record(@keys.drop(counts.done)) do |record|
        if record.nil?
          counts.gone += 1
        elsif destroyed?(record, authorize)
          audit&.call(record)
          counts.deleted += 1
        else
          counts.failed += 1
        end
        progress&.call(counts)
      end
      counts
    end

    # Yields each key's record in key order, or nil for a key whose record is gone.
    def each_record(keys)
      keys.each_slice(CHUNK_SIZE) do |chunk|
        records = @model.unscoped.where(@model.primary_key => chunk).index_by(&:id)
        chunk.each { yield records[it] }
      end
    end

    private

    def destroyed?(record, authorize)
      return false if authorize && !authorize.call(record)

      record.destroy
      record.destroyed?
    # Refusals the database or the model makes for one record; the walk goes on past them.
    rescue ActiveRecord::DeleteRestrictionError, ActiveRecord::InvalidForeignKey, ActiveRecord::RecordNotDestroyed
      false
    end
  end
end
