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
    def wait_for(queue)
      queue.pop(timeout: 2) || raise("timed out waiting for a worker thread")
    end

    def wait_until_stopped(thread)
      deadline = Process.clock_gettime(Process::CLOCK_MONOTONIC) + 2
      until thread.stop?
        raise "timed out waiting for #{thread.inspect} to block" if Process.clock_gettime(Process::CLOCK_MONOTONIC) > deadline

        Thread.pass
      end
    end

    def join_all(threads)
      threads.map { |thread| thread.join(2) }
    end

    # A worker left blocked by a failed handshake would hold the shared lock
    # and hang every later example.
    let(:releases) { [] }
    let(:workers) { [] }

    def worker(&)
      Thread.new(&).tap { workers << it }
    end

    after do
      releases.each { it << true }
      workers.each { it.kill.join(2) }
    end

    it "configures a cold model once, before any racing thread gets it" do
      entered = Queue.new
      release = Queue.new.tap { releases << it }
      evaluations = 0
      configured = false
      lazy_model = RailsAdminNext::Config::LazyModel.new(:Team) do
        evaluations += 1
        if evaluations == 1
          entered << true
          release.pop
        end
        configured = true
      end

      first = worker { lazy_model.target }
      wait_for(entered)
      second = worker { lazy_model.target.then { configured } }
      # Either the second thread waits on the lock, or it has already returned.
      wait_until_stopped(second)
      release << true

      expect(join_all([first, second])).to all(be_a(Thread))
      expect(evaluations).to eq 1
      expect(second.value).to be true
    end

    it "does not deadlock when racing models configure each other" do
      entered = Queue.new
      release = Queue.new.tap { releases << it }
      player = nil
      team = RailsAdminNext::Config::LazyModel.new(:Team) do
        entered << true
        release.pop
        player.add_deferred_block { register_instance_option("from_team") }
      end
      player = RailsAdminNext::Config::LazyModel.new(:Player) do
        team.add_deferred_block { register_instance_option("from_player") }
      end

      first = worker { team.target }
      wait_for(entered)
      second = worker { player.target }
      wait_until_stopped(second)
      release << true

      expect(join_all([first, second])).to all(be_a(Thread))
    end

    context "when another thread is autoloading the model class" do
      let(:probe_file) { File.join(Dir.mktmpdir, "lazy_model_autoload_probe.rb") }

      before do
        File.write(probe_file, <<~RUBY)
          class LazyModelAutoloadProbe
            probe = Thread.current[:lazy_model_probe]
            probe[:entered] << true
            probe[:release].pop
            probe[:lazy_model].add_deferred_block { register_instance_option("from_class_body") }
          end
        RUBY
        Object.autoload(:LazyModelAutoloadProbe, probe_file)
      end

      after do
        Object.send(:remove_const, :LazyModelAutoloadProbe) if Object.const_defined?(:LazyModelAutoloadProbe, false)
        FileUtils.rm_rf(File.dirname(probe_file))
      end

      it "does not deadlock when the class body adds a config block" do
        probe = {entered: Queue.new, release: Queue.new.tap { releases << it }}
        probe[:lazy_model] = RailsAdminNext::Config::LazyModel.new("LazyModelAutoloadProbe")

        loader = worker do
          Thread.current[:lazy_model_probe] = probe
          LazyModelAutoloadProbe
        end
        wait_for(probe[:entered])
        reader = worker { probe[:lazy_model].target }
        wait_until_stopped(reader)
        probe[:release] << true

        expect(join_all([loader, reader])).to all(be_a(Thread))
      end

      it "does not deadlock when another model's config block references the class" do
        probe = {entered: Queue.new, release: Queue.new.tap { releases << it }}
        probe[:lazy_model] = RailsAdminNext::Config::LazyModel.new("LazyModelAutoloadProbe")
        team = RailsAdminNext::Config::LazyModel.new(:Team) { LazyModelAutoloadProbe }

        loader = worker do
          Thread.current[:lazy_model_probe] = probe
          LazyModelAutoloadProbe
        end
        wait_for(probe[:entered])
        reader = worker { team.target }
        wait_until_stopped(reader)
        probe[:release] << true

        expect(join_all([loader, reader])).to all(be_a(Thread))
      end

      it "does not deadlock when the class body configures an initialized model" do
        probe = {entered: Queue.new, release: Queue.new.tap { releases << it }}
        probe[:lazy_model] = RailsAdminNext::Config::LazyModel.new(:Player)
        probe[:lazy_model].target
        team = RailsAdminNext::Config::LazyModel.new(:Team) { LazyModelAutoloadProbe }

        loader = worker do
          Thread.current[:lazy_model_probe] = probe
          LazyModelAutoloadProbe
        end
        wait_for(probe[:entered])
        reader = worker { team.target }
        wait_until_stopped(reader)
        probe[:release] << true

        expect(join_all([loader, reader])).to all(be_a(Thread))
      end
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

    it "evaluates a block added while the model's own deferred blocks run" do
      evaluated = false
      lazy_model = RailsAdminNext::Config::LazyModel.new(:Team) do
        lazy_model.add_deferred_block { evaluated = true }
      end

      lazy_model.target

      expect(evaluated).to be true
    end

    it "keeps the blocks a failed evaluation did not finish" do
      attempts = 0
      evaluated = false
      lazy_model = RailsAdminNext::Config::LazyModel.new(:Team) { raise "broken config" if (attempts += 1) == 1 }
      lazy_model.add_deferred_block { evaluated = true }

      expect { lazy_model.target }.to raise_error("broken config")
      lazy_model.target

      expect(attempts).to eq 2
      expect(evaluated).to be true
    end

    it "keeps the model uninitialized while a nested target call returns early" do
      attempts = 0
      evaluated = false
      lazy_model = RailsAdminNext::Config::LazyModel.new(:Team) { lazy_model.target }
      lazy_model.add_deferred_block do
        raise "broken config" if (attempts += 1) == 1
        evaluated = true
      end

      expect { lazy_model.target }.to raise_error("broken config")
      lazy_model.target

      expect(evaluated).to be true
    end

    it "keeps the blocks when ordering them fails" do
      subject.add_deferred_block(&:hide)

      expect { subject.target }.to raise_error(NoMethodError)
      expect { subject.target }.to raise_error(NoMethodError)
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
