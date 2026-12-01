# frozen_string_literal: true

require "spec_helper"

RSpec.describe RailsAdminNext::BulkDeleteJob, active_record: true do
  let(:progress) { RailsAdminNext::BulkDeletion::Progress }

  def start(keys) = progress.start(model_name: "Player", total: keys.size, refused: 0, slices: 1, list_path: nil)

  def run(model_name, keys, id = start(keys)) = described_class.perform_now(model_name, keys, id, 0)

  it "counts a record that is already gone as gone, not failed" do
    player = FactoryBot.create(:player)
    id = start([player.id, player.id + 1000])
    run("Player", [player.id, player.id + 1000], id)

    expect(progress.summary(id)).to have_attributes(state: :finished, deleted: 1, failed: 0, gone: 1, done: 2)
  end

  it "counts a foreign-key refusal as failed and destroys the records after it", :aggregate_failures do
    refused, *rest = FactoryBot.create_list(:player, 3).sort_by(&:id).reverse
    allow_any_instance_of(Player).to receive(:destroy_hook) { |player| raise ActiveRecord::InvalidForeignKey, "referenced" if player.id == refused.id }
    id = start([refused, *rest].map(&:id))
    run("Player", [refused, *rest].map(&:id), id)

    expect(progress.summary(id)).to have_attributes(deleted: 2, failed: 1)
    expect(Player.all).to eq [refused]
  end

  it "leaves its entry stopped with the counts so far and re-raises on an unexpected error", :aggregate_failures do
    first, failing = FactoryBot.create_list(:player, 2).sort_by(&:id).reverse
    allow_any_instance_of(Player).to receive(:destroy_hook) { |player| raise ActiveRecord::StatementInvalid, "boom" if player.id == failing.id }
    id = start([first.id, failing.id])

    expect { run("Player", [first.id, failing.id], id) }.to raise_error(ActiveRecord::StatementInvalid)
    expect(progress.summary(id)).to have_attributes(state: :stopped, deleted: 1, done: 1)
  end

  it "runs the same slice twice without raising or counting past the total", :aggregate_failures do
    keys = FactoryBot.create_list(:player, 2).map(&:id).sort.reverse
    id = start(keys)
    run("Player", keys, id)
    run("Player", keys, id)

    expect(progress.summary(id)).to have_attributes(state: :finished, deleted: 2, done: 2)
  end

  it "keeps the records an attempt destroyed before raising counted as deleted on its retry", :aggregate_failures do
    first, failing = FactoryBot.create_list(:player, 2).sort_by(&:id).reverse
    attempts = 0
    allow_any_instance_of(Player).to receive(:destroy_hook) { |player| raise ActiveRecord::StatementInvalid, "boom" if player.id == failing.id && (attempts += 1) == 1 }
    id = start([first.id, failing.id])

    expect { run("Player", [first.id, failing.id], id) }.to raise_error(ActiveRecord::StatementInvalid)
    run("Player", [first.id, failing.id], id)
    expect(progress.summary(id)).to have_attributes(state: :finished, deleted: 2, gone: 0, done: 2)
  end

  it "reports progress while it walks a large slice" do
    stub_const("RailsAdminNext::BulkDeleteJob::REPORT_EVERY", 2)
    keys = FactoryBot.create_list(:player, 5).map(&:id).sort.reverse
    id = start(keys)
    writes = []
    allow(progress).to receive(:write_slice).and_wrap_original { |original, *args, **kwargs| writes << [args[2].done, kwargs[:state]] && original.call(*args, **kwargs) }
    run("Player", keys, id)

    expect(writes).to eq [[0, :running], [2, :running], [4, :running], [5, :finished]]
  end

  it "destroys composite-key records", composite_primary_keys: true do
    fanships = FactoryBot.create_list(:fanship, 2)
    run("Fanship", fanships.map(&:id))
    expect(Fanship.count).to eq 0
  end

  it "destroys records a default_scope hides" do
    hidden = Comment::Confirmed.unscoped.create!(content: "not confirmed")
    run("Comment::Confirmed", [hidden.id])
    expect(Comment.where(id: hidden.id)).not_to exist
  end

  it "attributes PaperTrail versions to the submitting user", :aggregate_failures do
    record = FactoryBot.create(:paper_trail_test)
    with_versioning do
      described_class.perform_now("PaperTrailTest", [record.id], start([record.id]), 0, "42")
    end

    version = PaperTrail::Version.where(item_type: "PaperTrailTest", item_id: record.id, event: "destroy").sole
    expect(version.whodunnit).to eq "42"
  end
end
