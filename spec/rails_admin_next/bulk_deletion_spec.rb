# frozen_string_literal: true

require "spec_helper"

RSpec.describe RailsAdminNext::BulkDeletion, active_record: true do
  let(:players) { RailsAdminNext::AbstractModel.new(Player) }

  def walk(abstract_model, keys, **)
    described_class.new(abstract_model, keys).destroy(**)
  end

  describe ".keys" do
    it "returns the relation's primary keys in descending order, ignoring its own order" do
      created = FactoryBot.create_list(:player, 3)
      expect(described_class.keys(Player.order(:name))).to eq created.map(&:id).sort.reverse
    end

    it "returns each record once when an eager-loaded join repeats it" do
      player = FactoryBot.create(:player)
      FactoryBot.create_list(:comment, 2, commentable: player)
      relation = Player.includes(:comments).references(:comments).where.not(comments: {id: nil})

      expect(described_class.keys(relation)).to eq [player.id]
    end

    it "returns composite keys as tuples", composite_primary_keys: true do
      fanships = FactoryBot.create_list(:fanship, 2)
      expect(described_class.keys(Fanship.all)).to match_array fanships.map(&:id)
    end
  end

  describe ".digest" do
    it "is the same for the same keys in any order and differs once one key changes", :aggregate_failures do
      digest = described_class.digest(players, [3, 1, 2])

      expect(described_class.digest(players, [1, 2, 3])).to eq digest
      expect(described_class.digest(players, [1, 2, 4])).not_to eq digest
      expect(described_class.digest(players, [1, 2])).not_to eq digest
    end

    it "tells apart keys whose concatenation is the same" do
      expect(described_class.digest(players, [1, 23])).not_to eq described_class.digest(players, [12, 3])
    end
  end

  describe "#destroy" do
    it "destroys every key and counts them" do
      created = FactoryBot.create_list(:player, 3)
      counts = walk(players, created.map(&:id))

      expect(counts.to_h).to eq(deleted: 3, failed: 0, gone: 0)
      expect(Player.count).to eq 0
    end

    it "counts a key whose record is gone as gone, neither deleted nor failed" do
      player = FactoryBot.create(:player)
      expect(walk(players, [player.id, player.id + 1000]).to_h).to eq(deleted: 1, failed: 0, gone: 1)
    end

    it "counts a refused record as failed and leaves it in place", :aggregate_failures do
      kept, destroyed = FactoryBot.create_list(:player, 2)
      counts = walk(players, [kept.id, destroyed.id], authorize: ->(record) { record != kept })

      expect(counts.to_h).to eq(deleted: 1, failed: 1, gone: 0)
      expect(Player.all).to eq [kept]
    end

    it "audits each destroyed record and only those" do
      kept, destroyed = FactoryBot.create_list(:player, 2)
      audited = []
      walk(players, [kept.id, destroyed.id], authorize: ->(record) { record != kept }, audit: ->(record) { audited << record.id })

      expect(audited).to eq [destroyed.id]
    end

    it "walks in descending key order, chunk by chunk" do
      stub_const("RailsAdminNext::BulkDeletion::CHUNK_SIZE", 2)
      created = FactoryBot.create_list(:player, 5)
      order = []
      walk(players, described_class.keys(Player.all), audit: ->(record) { order << record.id })

      expect(order).to eq created.map(&:id).sort.reverse
    end

    it "destroys records the model's default_scope hides" do
      hidden = Comment::Confirmed.unscoped.create!(content: "not confirmed")
      confirmed = FactoryBot.create(:comment_confirmed)
      model = RailsAdminNext::AbstractModel.new(Comment::Confirmed)

      expect(walk(model, [hidden.id, confirmed.id]).to_h).to eq(deleted: 2, failed: 0, gone: 0)
      expect(Comment.where(id: [hidden.id, confirmed.id])).not_to exist
    end

    it "destroys composite-key records", composite_primary_keys: true do
      fanships = FactoryBot.create_list(:fanship, 3)
      model = RailsAdminNext::AbstractModel.new(Fanship)

      expect(walk(model, fanships[0..1].map(&:id)).to_h).to eq(deleted: 2, failed: 0, gone: 0)
      expect(Fanship.all).to eq [fanships[2]]
    end

    it "counts a foreign-key refusal, a restricting association and RecordNotDestroyed as failed and goes on", :aggregate_failures do
      created = FactoryBot.create_list(:player, 4)
      errors = {created[3].id => ActiveRecord::InvalidForeignKey, created[2].id => ActiveRecord::DeleteRestrictionError, created[1].id => ActiveRecord::RecordNotDestroyed}
      allow_any_instance_of(Player).to receive(:destroy_hook) do |player|
        raise errors[player.id], "refused" if errors.key?(player.id)
      end

      expect(walk(players, created.map(&:id).sort.reverse).to_h).to eq(deleted: 1, failed: 3, gone: 0)
      expect(Player.where(id: created[0].id)).not_to exist
    end

    it "lets an unexpected error escape after destroying and auditing the records before it", :aggregate_failures do
      failing, first = FactoryBot.create_list(:player, 2)
      allow_any_instance_of(Player).to receive(:destroy_hook) do |player|
        raise ActiveRecord::StatementInvalid, "boom" if player.id == failing.id
      end
      audited = []

      expect { walk(players, [first.id, failing.id], audit: ->(record) { audited << record.id }) }.to raise_error(ActiveRecord::StatementInvalid)
      expect(audited).to eq [first.id]
      expect(Player.where(id: first.id)).not_to exist
    end

    it "reports the counts after each record" do
      created = FactoryBot.create_list(:player, 2)
      seen = []
      walk(players, created.map(&:id), progress: ->(counts) { seen << counts.to_h })

      expect(seen).to eq [{deleted: 1, failed: 0, gone: 0}, {deleted: 2, failed: 0, gone: 0}]
    end

    it "resumes after the keys already counted, keeping their counts" do
      created = FactoryBot.create_list(:player, 3).map(&:id).sort.reverse
      Player.where(id: created.first).delete_all
      start = described_class::Counts.new(deleted: 1, failed: 0, gone: 0)

      expect(walk(players, created, start:).to_h).to eq(deleted: 3, failed: 0, gone: 0)
    end
  end
end
