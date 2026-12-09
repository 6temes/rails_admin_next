# frozen_string_literal: true

require "monitor"
require "rails_admin_next/config/model"

module RailsAdminNext
  module Config
    class LazyModel < BasicObject
      # Concurrent first requests would otherwise each evaluate the deferred
      # blocks against the same Config::Model. Shared across models because a
      # config block can read another model, and per-model locks taken in
      # opposite orders deadlock. Reentrant because a config block may reach
      # this lazy model again.
      LOCK = ::Monitor.new

      def initialize(entity, &block)
        @entity = entity
        @deferred_blocks = [*block]
        # Guards only the queue, never a config block. Adding a block never
        # takes LOCK, so a class body adding one while another thread holds
        # LOCK and waits on that class's autoload can still finish.
        @queue_lock = ::Thread::Mutex.new
        @initialized = false
        @draining = false
      end

      def add_deferred_block(&block)
        queued = @queue_lock.synchronize { @deferred_blocks << block unless @initialized }
        @model.instance_eval(&block) unless queued
      end

      def target
        return @model if @initialized

        # Built outside the lock because it constantizes the model: a thread
        # autoloading that class may need the lock for the class body's
        # config block before the constant resolves.
        model = ::RailsAdminNext::Config::Model.new(@entity)
        LOCK.synchronize { initialize_model(model) }
      end

      def method_missing(method_name, *, &)
        target.send(method_name, *, &)
      end

      def respond_to_missing?(method_name, include_private = false)
        super || target.respond_to?(method_name, include_private)
      end

      private

      def initialize_model(model)
        @model ||= model
        # A config block reaching this model again gets it as configured so
        # far; only the outermost call may mark it initialized.
        drain_deferred_blocks unless @draining
        @model
      end

      def drain_deferred_blocks
        @draining = true
        # When evaluating multiple configuration blocks, the order of
        # execution is important. As one would expect (in my opinion),
        # options defined within a resource should take precedence over
        # more general options defined in an initializer. This way,
        # general settings for a number of resources could be specified
        # in the initializer, while models could override these settings
        # later, if required.
        #
        # CAVEAT: It cannot be guaranteed that blocks defined in an initializer
        # will be loaded (and adde to @deferred_blocks) first. For instance, if
        # the initializer references a model class before defining
        # a RailsAdminNext configuration block, the configuration from the
        # resource will get added to @deferred_blocks first:
        #
        #     # app/models/some_model.rb
        #     class SomeModel
        #       rails_admin_next do
        #         :
        #       end
        #     end
        #
        #     # config/initializers/rails_admin_next.rb
        #     model = 'SomeModel'.constantize # blocks from SomeModel get loaded
        #     model.config model do           # blocks from initializer gets loaded
        #       :
        #     end
        #
        # Thus, sort all blocks to execute for a resource by Proc.source_path,
        # to guarantee that blocks from 'config/initializers' evaluate before
        # blocks defined within a model class.
        #
        # Drained in batches: a block may add another while it runs.
        while (pending = next_deferred_blocks)
          begin
            pending = pending
              .partition { |block| block.source_location.first =~ %r{config/initializers} }
              .flatten
            until pending.empty?
              @model.instance_eval(&pending.first)
              pending.shift
            end
          ensure
            # A raising block stays queued, so the next call raises again
            # instead of marking a half-configured model initialized.
            @queue_lock.synchronize { @deferred_blocks.unshift(*pending) } if pending.any?
          end
        end
      ensure
        @draining = false
      end

      def next_deferred_blocks
        @queue_lock.synchronize do
          if @deferred_blocks.empty?
            @initialized = true
            nil
          else
            @deferred_blocks.slice!(0..)
          end
        end
      end
    end
  end
end
