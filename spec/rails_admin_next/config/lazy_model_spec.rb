# frozen_string_literal: true

require "spec_helper"

RSpec.describe RailsAdminNext::Config::LazyModel do
  subject { RailsAdminNext::Config::LazyModel.new(:Team, &block) }
  let(:block) { proc { register_instance_option("parameter") } } # an arbitrary instance method we can spy on

  describe "#initialize" do
    it "doesn't evaluate the block immediately" do
      expect_any_instance_of(RailsAdminNext::Config::Model).not_to receive(:register_instance_option)
      subject
    end

    it "evaluates block when reading" do
      expect_any_instance_of(RailsAdminNext::Config::Model).to receive(:register_instance_option).with("parameter")
      subject.groups # an arbitrary instance method on RailsAdminNext::Config::Model to wake up lazy_model
    end

    it "evaluates config block only once" do
      expect_any_instance_of(RailsAdminNext::Config::Model).to receive(:register_instance_option).once.with("parameter")

      subject.groups
      subject.groups
    end
  end

  describe "#target" do
    it "evaluates the deferred blocks once when threads race on a cold model" do
      entered = Queue.new
      release = Queue.new
      evaluations = 0
      lazy_model = RailsAdminNext::Config::LazyModel.new(:Team) do
        evaluations += 1
        if evaluations == 1
          entered << true
          release.pop
        end
      end

      first = Thread.new { lazy_model.target }
      entered.pop
      second = Thread.new { lazy_model.target }
      # Either the second thread waits on the lock, or it has already run the
      # blocks itself and finished.
      Thread.pass until second.stop?
      release << true
      [first, second].each(&:join)

      expect(evaluations).to eq 1
    end

    it "does not deadlock when racing models configure each other" do
      entered = Queue.new
      release = Queue.new
      player = nil
      team = RailsAdminNext::Config::LazyModel.new(:Team) do
        entered << true
        release.pop
        player.add_deferred_block { register_instance_option("from_team") }
      end
      player = RailsAdminNext::Config::LazyModel.new(:Player) do
        team.add_deferred_block { register_instance_option("from_player") }
      end

      first = Thread.new { team.target }
      entered.pop
      second = Thread.new { player.target }
      Thread.pass until second.stop?
      release << true
      joined = [first.join(2), second.join(2)]
      [first, second].each(&:kill)

      expect(joined).to all(be_a(Thread))
    end
  end

  describe "#add_deferred_block" do
    let(:another_block) { proc { register_instance_option("parameter2") } }

    it "doesn't evaluate the block immediately" do
      expect_any_instance_of(RailsAdminNext::Config::Model).not_to receive(:register_instance_option).with("parameter2")
      subject.add_deferred_block(&another_block)
    end

    it "evaluates the block immediately after initialization" do
      subject.target
      expect_any_instance_of(RailsAdminNext::Config::Model).to receive(:register_instance_option).with("parameter2")
      subject.add_deferred_block(&another_block)
    end
  end

  context "when a method is defined in Kernel" do
    before do
      Kernel.module_eval do
        def weight
          42
        end
      end
    end

    after do
      Kernel.module_eval do
        undef weight
      end
    end

    it "proxies calls for the method to @object" do
      expect(subject.weight).to eq 0
    end
  end
end
