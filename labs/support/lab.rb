# frozen_string_literal: true

# The kit of the labs: what is the same for every recipe that is tried against
# its service in Docker. A lab declares itself once, in its spec_helper.rb,
# with Lab.define; README.md in the folder above says how.

require 'api_recipes'
require 'rspec/core'
require 'rspec/expectations'

module Lab
  class Error < StandardError; end

  # The root of the cookbook.
  ROOT = File.expand_path('../..', __dir__)

  require_relative 'lab/secrets'
  require_relative 'lab/calls'
  require_relative 'lab/compose'
  require_relative 'lab/session'
  require_relative 'lab/helpers'

  class << self
    # Declares the lab of this rspec process and hooks it to the suite. The
    # options are the ones of Lab::Session.new.
    def define(hooks: RSpec.configuration, **options)
      if @session
        raise Error, "one lab for each rspec process: #{@session.recipe} is already declared. Run each lab with its own command."
      end

      session = Session.new(**options)
      @session = session
      hooks.order = :defined
      hooks.include(Helpers)
      hooks.before(:suite) { session.start }
      hooks.after(:suite) { session.finish(complete: Lab.complete_run?(session)) }
      session
    end

    def session
      @session || raise(Error, 'no lab is declared: a spec file of a lab starts with require_relative "spec_helper"')
    end

    # For the specs of the kit.
    def reset!
      @session = nil
    end

    # True when every example of every spec file of the lab ran: all the files
    # were loaded, no filter left an example out, and nobody interrupted rspec.
    def complete_run?(session, world: RSpec.world, files: RSpec.configuration.files_to_run)
      loaded = files.map { |file| File.expand_path(file) }
      !world.wants_to_quit && (session.spec_files - loaded).empty? &&
        world.all_examples.size.positive? && world.example_count == world.all_examples.size
    end
  end
end
