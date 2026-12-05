# frozen_string_literal: true

require 'json'
require 'uri'
require 'yaml'
require_relative '../../support/lab'

# What the spec files of the rabbitmq lab share. Every name and password here
# is a lab value: the broker listens on 127.0.0.1 for the time of a run.
module RabbitmqLab
  COMPOSE_FILE = File.expand_path('../compose.yml', __dir__)

  def admin = 'recipe-lab'
  def admin_pass = 'recipe-lab-password'
  def n1 = 'rabbit@rmq1'
  def n2 = 'rabbit@rmq2'
  def n3 = 'rabbit@rmq3'

  # The password of a user that a spec file makes: declared as a secret of the
  # lab every time it is asked for.
  def password(name) = secret("#{name}-password")

  # The consumer of a trace is a client of the broker: it logs in with these.
  # Without them it logs in as guest, which this broker does not have.
  def tracer = { tracer_connection_username: admin, tracer_connection_password: admin_pass }

  # The answers about traces repeat some keys, and json 3 refuses them.
  def trace_data(response) = JSON.parse(response.body.to_s, allow_duplicate_key: true)

  def names(list) = list.map { |item| item['name'] }

  def page?(value) = value.is_a?(Hash) && value.key?('items') && value.key?('page_count')

  def quietly
    yield
  rescue StandardError
    nil
  end

  # One thing that must be true. The label is all that a failure shows: never
  # a body, which can hold the hash of a password.
  def check(label, _shown = nil)
    value = begin
      yield
    rescue StandardError => e
      RSpec::Expectations.fail_with("#{label}: #{e.class}")
    end
    expect(value).to be_truthy, label
  end

  # A request that prepares or checks something through a call that another
  # spec file owns: its code is checked, and it is not noted as a call.
  def prepare(endpoint, expect: 200..299)
    response = begin
      endpoint.run
    rescue ApiRecipes::ResponseCodeNotAsExpected => e
      e.response
    end
    problem = Lab::Helpers.problem(response.code, expect, false)
    RSpec::Expectations.fail_with("#{endpoint.definition.full_name} answered #{response.code}: #{problem}") if problem
    response
  end

  def remove_vhost(name)
    quietly { api.vhosts.unprotect_from_deletion(name).run }
    quietly { api.vhosts.delete(name).run }
  end

  def remove_user(name) = quietly { api.users.delete(name).run }

  # The user, the password and the virtual host of the stream client, read
  # from compose.yml, the only place where they are written.
  def stream_client
    command = YAML.safe_load_file(COMPOSE_FILE, aliases: true).dig('services', 'stream-client', 'command')
    uri = URI.parse(command[command.index('--uris') + 1])
    { user: uri.user, password: uri.password, vhost: uri.path.delete_prefix('/') }
  end
end

Lab.define(
  recipe: 'rabbitmq',
  service: 'rmq1', port: 15_672,
  values: lambda { |port|
    { basic_auth: { user: 'recipe-lab', pass: 'recipe-lab-password' },
      variables: { protocol: 'http', host: '127.0.0.1', port: port } }
  },
  secrets: ['recipe-lab-password'],
  ready: ->(api) { api.nodes.run.data.count { |node| node['running'] } == 3 },
  banner: ->(api) { "RabbitMQ #{api.overview.run.data['rabbitmq_version']}" }
)

RSpec.configure { |config| config.include(RabbitmqLab) }
