# frozen_string_literal: true

require_relative 'spec_helper'

# Definitions, exported and imported: 6 calls of the recipe.
RSpec.describe 'rabbitmq: definitions, exported and imported', :aggregate_failures do
  state = {}

  def v = 'lab-definitions-v1'

  before(:context) do
    api.vhosts.create_or_update(v).run
    api.queues.declare(v, 'lab-definitions.q1', json: { durable: true, arguments: { 'x-queue-type' => 'classic' } }).run
  end

  after(:context) do
    remove_vhost(v)
  end

  example 'definitions' do
    r = call(api.definitions)
    check('definitions: users, vhosts, queues', data(r)) { %w[rabbit_version users vhosts queues exchanges bindings].all? { |k| data(r).key?(k) } }
  end

  example 'definitions with download' do
    r = call(api.definitions(params: { download: 'defs.json' }))
    check('definitions: download makes it an attachment') { r.headers['Content-Disposition'].to_s.include?('defs.json') }
  end

  example 'definitions.in_vhost' do
    r = call(api.definitions.in_vhost(v))
    check('definitions.in_vhost: the queues of the vhost', data(r)) { names(data(r)['queues']).include?('lab-definitions.q1') }
  end

  example 'definitions.import_into_vhost' do
    state[:queue] = { durable: true, auto_delete: false, arguments: {} }
    call(api.definitions.import_into_vhost(v, json: { queues: [state[:queue].merge(name: 'lab-definitions.imported')] }), expect: 204)
  end

  example 'definitions.import' do
    call(api.definitions.import(json: { queues: [state[:queue].merge(name: 'lab-definitions.imported2', vhost: v)] }), expect: 204)
  end

  example 'all_configuration' do
    r = call(api.all_configuration)
    check('all_configuration: the same document', data(r)) { data(r).key?('rabbit_version') }
  end

  example 'all_configuration.import' do
    call(api.all_configuration.import(json: { queues: [state[:queue].merge(name: 'lab-definitions.imported3', vhost: v)] }), expect: 204)
    check('the three imports made their queues') { %w[lab-definitions.imported lab-definitions.imported2 lab-definitions.imported3].all? { |q| api.queues.show(v, q).run.code == 200 } }
  end
end
