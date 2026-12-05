# frozen_string_literal: true

require_relative 'spec_helper'

RSpec.describe Lab do
  # Stands for RSpec.configuration: notes the hooks it is given.
  let(:hooks) do
    Class.new do
      attr_accessor :order
      attr_reader :included, :before_suite, :after_suite

      def initialize
        @included = []
        @before_suite = []
        @after_suite = []
      end

      def include(mod) = @included << mod
      def before(scope, &block) = (@before_suite << block if scope == :suite)
      def after(scope, &block) = (@after_suite << block if scope == :suite)
    end.new
  end
  let(:options) do
    { recipe: 'demo', service: 'web', port: 8080, values: ->(port) { { variables: { port: port } } },
      root: fixtures, compose: fake_compose, out: output, environment: {} }
  end

  def world(quit: false, ran: 4, loaded: 4)
    double('world', wants_to_quit: quit, example_count: ran, all_examples: Array.new(loaded))
  end

  describe '.define' do
    it 'hooks the lab to the suite: the order of the file, the helpers, one start and one finish' do
      session = described_class.define(hooks: hooks, **options)
      expect(described_class.session).to be(session)
      expect(hooks.order).to eq(:defined)
      expect(hooks.included).to eq([Lab::Helpers])
      expect([hooks.before_suite.size, hooks.after_suite.size]).to eq([1, 1])
    end

    it 'starts the lab before the suite and finishes it after' do
      session = described_class.define(hooks: hooks, **options)
      allow(described_class).to receive(:complete_run?).with(session).and_return(false)
      hooks.before_suite.first.call
      expect(session.port).to eq(51_413)
      hooks.after_suite.first.call
      expect(output.string).to include('partial run, 0 of 3 calls')
      expect(fake_compose.asked.last).to eq(:down)
    end

    it 'refuses a second lab in the same rspec process' do
      described_class.define(hooks: hooks, **options)
      expect { described_class.define(hooks: hooks, **options, recipe: 'other') }
        .to raise_error(Lab::Error, /one lab for each rspec process: demo is already declared/)
      expect(hooks.before_suite.size).to eq(1)
    end
  end

  describe '.session' do
    it 'raises when no lab is declared' do
      expect { described_class.session }.to raise_error(Lab::Error, /no lab is declared/)
    end
  end

  describe '.complete_run?' do
    let(:session) { demo_session }
    let(:files) { session.spec_files }

    it 'is true when every file of the lab was loaded and every example ran' do
      expect(described_class.complete_run?(session, world: world, files: files)).to be(true)
    end

    it 'is true when the files are given with relative paths' do
      relative = Dir.chdir(fixtures) { described_class.complete_run?(session, world: world, files: Dir['labs/demo/spec/*_spec.rb']) }
      expect(relative).to be(true)
    end

    it 'is false when a file of the lab was not loaded' do
      expect(described_class.complete_run?(session, world: world, files: files.first(1))).to be(false)
    end

    it 'is false when a filter left an example out' do
      expect(described_class.complete_run?(session, world: world(ran: 3), files: files)).to be(false)
    end

    it 'is false when rspec was interrupted, even though the two counts are the same' do
      expect(described_class.complete_run?(session, world: world(quit: true), files: files)).to be(false)
    end

    it 'is false when there is no example at all' do
      expect(described_class.complete_run?(session, world: world(ran: 0, loaded: 0), files: files)).to be(false)
    end
  end
end
