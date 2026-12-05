# frozen_string_literal: true

require 'uri'
require_relative '../lab'

# No spec of the kit starts Docker: a command that reaches the real runner
# stops the example.
Lab::Compose.runner = lambda do |_env, argv|
  raise "the specs of the kit never start Docker: #{argv.join(' ')}"
end

module KitSpec
  FIXTURES = File.expand_path('fixtures', __dir__)

  # Stands for Lab::Compose: notes what it is asked and starts nothing.
  class FakeCompose
    attr_reader :asked
    attr_accessor :available, :fail_down

    def initialize
      @asked = []
      @available = true
      @fail_down = false
    end

    def available?
      @asked << :available?
      @available
    end

    def down
      @asked << :down
      raise Lab::Error, 'docker compose down failed' if @fail_down
    end

    def up
      @asked << :up
    end

    def port(service, container_port)
      @asked << [:port, service, container_port]
      51_413
    end

    def down_command = 'docker compose -p api-recipes-lab-demo down'
  end

  def fixtures = FIXTURES

  def fake_compose = @fake_compose ||= FakeCompose.new

  def output = @output ||= StringIO.new

  # A session of the demo lab of the fixtures, with a Compose that starts nothing.
  def demo_session(environment: {}, **options)
    Lab::Session.new(recipe: 'demo', service: 'web', port: 8080,
                     values: ->(port) { { variables: { port: port } } },
                     root: fixtures, compose: fake_compose, out: output, environment: environment, **options)
  end

  # Stands for an endpoint of the gem: answers with code and body, or raises error.
  def endpoint(name: 'demo.ping', verb: :post, code: 200, body: '{}', error: nil)
    response = double('response', code: code, body: body, uri: URI('http://127.0.0.1:51413/api/ping?token=QUERY-MARK'))
    definition = double('definition', full_name: name, verb: verb)
    run = error ? -> { raise error.call(response) } : -> { response }
    double('endpoint', definition: definition).tap { |fake| allow(fake).to receive(:run) { run.call } }
  end
end

RSpec.configure do |config|
  config.include KitSpec
  config.after do
    ApiRecipes.reset!
    Lab.reset!
  end
end
