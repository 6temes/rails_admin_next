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
    ensure
      threads.each(&:kill)
    end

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
      wait_for(entered)
      second = Thread.new { lazy_model.target }
      # Either the second thread waits on the lock, or it has already run the
      # blocks itself and finished.
      wait_until_stopped(second)
      release << true

      expect(join_all([first, second])).to all(be_a(Thread))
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
      wait_for(entered)
      second = Thread.new { player.target }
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
        probe = {entered: Queue.new, release: Queue.new}
        probe[:lazy_model] = RailsAdminNext::Config::LazyModel.new("LazyModelAutoloadProbe")

        loader = Thread.new do
          Thread.current[:lazy_model_probe] = probe
          LazyModelAutoloadProbe
        end
        wait_for(probe[:entered])
        reader = Thread.new { probe[:lazy_model].target }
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
