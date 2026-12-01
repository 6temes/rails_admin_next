# frozen_string_literal: true

require "spec_helper"

RSpec.describe RailsAdminNext::BulkDeletion::Progress do
  include ActiveSupport::Testing::TimeHelpers

  let(:counts) { RailsAdminNext::BulkDeletion::Counts }

  def start(total: 20, refused: 3, slices: 2)
    described_class.start(model_name: "Player", total:, refused:, slices:, list_path: "/admin/player?query=a")
  end

  def summary(id) = described_class.summary(id)

  it "starts a running deletion that counts the refused records as done and failed", :aggregate_failures do
    id = start
    expect(summary(id)).to have_attributes(state: :running, total: 20, done: 3, failed: 3, deleted: 0, gone: 0, model_name: "Player", list_path: "/admin/player?query=a")
  end

  it "sums the slice entries" do
    id = start
    described_class.write_slice(id, 0, counts.new(deleted: 4, failed: 1, gone: 0), state: :running)
    described_class.write_slice(id, 1, counts.new(deleted: 2, failed: 0, gone: 1), state: :running)

    expect(summary(id)).to have_attributes(state: :running, done: 11, deleted: 6, failed: 4, gone: 1)
  end

  it "keeps done within the total when a retry overwrites a slice entry" do
    id = start(total: 10, refused: 0, slices: 1)
    described_class.write_slice(id, 0, counts.new(deleted: 6, failed: 0, gone: 0), state: :errored)
    described_class.write_slice(id, 0, counts.new(deleted: 10, failed: 0, gone: 0), state: :finished)

    expect(summary(id)).to have_attributes(state: :finished, done: 10, deleted: 10)
  end

  it "reads back a slice's own entry" do
    id = start
    described_class.write_slice(id, 1, counts.new(deleted: 4, failed: 1, gone: 2), state: :running)

    expect(described_class.slice_counts(id, 1).to_h).to eq(deleted: 4, failed: 1, gone: 2)
    expect(described_class.slice_counts(id, 0)).to be_nil
  end

  it "is finished only once every slice entry is finished", :aggregate_failures do
    id = start
    described_class.write_slice(id, 0, counts.new(deleted: 9, failed: 0, gone: 0), state: :finished)
    expect(summary(id).state).to eq :running

    described_class.write_slice(id, 1, counts.new(deleted: 8, failed: 0, gone: 0), state: :finished)
    expect(summary(id).state).to eq :finished
  end

  it "is stopped, with the counts so far, when one slice recorded an error" do
    id = start
    described_class.write_slice(id, 0, counts.new(deleted: 5, failed: 0, gone: 0), state: :errored)
    described_class.write_slice(id, 1, counts.new(deleted: 2, failed: 0, gone: 0), state: :running)

    expect(summary(id)).to have_attributes(state: :stopped, deleted: 7, done: 10)
  end

  it "is stopped when a slice that has written then goes quiet for more than 5 minutes", :aggregate_failures do
    id = start
    described_class.write_slice(id, 0, counts.new(deleted: 5, failed: 0, gone: 0), state: :running)

    travel 4.minutes
    expect(summary(id).state).to eq :running
    travel 2.minutes
    expect(summary(id).state).to eq :stopped
  end

  it "is running while no slice has written for 2 minutes, and unavailable rather than stopped after 6", :aggregate_failures do
    id = start

    travel 2.minutes
    expect(summary(id).state).to eq :running
    travel 4.minutes
    expect(summary(id).state).to eq :unavailable
  end

  it "returns to running when a retry writes an errored slice again" do
    id = start
    described_class.write_slice(id, 0, counts.new(deleted: 5, failed: 0, gone: 0), state: :errored)
    described_class.write_slice(id, 0, counts.new(deleted: 5, failed: 0, gone: 0), state: :running)

    expect(summary(id).state).to eq :running
  end

  it "is unavailable without its meta entry" do
    expect(summary(SecureRandom.uuid).state).to eq :unavailable
  end

  it "is unavailable once its entries have expired" do
    id = start
    described_class.write_slice(id, 0, counts.new(deleted: 5, failed: 0, gone: 0), state: :running)

    travel 25.hours
    expect(summary(id).state).to eq :unavailable
  end

  describe ".working_cache?" do
    it "is true for a store that keeps entries" do
      expect(described_class).to be_working_cache
    end

    it "is false for a null store, even where its local cache reads a write back", :aggregate_failures do
      store = ActiveSupport::Cache::NullStore.new
      allow(Rails).to receive(:cache).and_return(store)

      store.with_local_cache do
        store.write("probe", 1)
        expect(store.read("probe")).to eq 1
        expect(described_class).not_to be_working_cache
      end
    end
  end

  it "has the dummy app keep its cache in development whatever the caching toggle says" do
    source = File.read(Rails.root.join("config/environments/development.rb"))
    toggle = source[/if Rails\.root\.join\("tmp\/caching-dev\.txt"\).*?\n  end\n/m]

    expect(toggle).not_to include("cache_store")
    expect(source).to match(/^  config\.cache_store = :file_store/)
  end
end
