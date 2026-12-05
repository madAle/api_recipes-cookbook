# frozen_string_literal: true

require_relative 'spec_helper'

# Federation links: 6 calls of the recipe.
RSpec.describe 'rabbitmq: federation links', :aggregate_failures do
  state = {}

  def v = 'lab-federation-v1'

  before(:context) do
    api.vhosts.create_or_update(v).run
    api.users.create_or_update('lab-federation-shovel', json: { password: password('lab-federation-shovel'), tags: '' }).run
    api.permissions.set(v, 'lab-federation-shovel', json: { configure: '.*', write: '.*', read: '.*' }).run
  end

  after(:context) do
    remove_user('lab-federation-shovel')
    remove_vhost(v)
  end

  example 'federation_links' do
    topic = { type: 'topic', durable: true, auto_delete: false, internal: false, arguments: {} }
    prepare(api.parameters.set('federation-upstream', v, 'lab-federation-up', json: { value: { uri: "amqp://lab-federation-shovel:#{password('lab-federation-shovel')}@rmq2/lab-federation-v1", 'max-hops' => 1 } }), expect: 201)
    prepare(api.parameters.set('federation-upstream', v, 'lab-federation-down', json: { value: { uri: 'amqp://nobody:wrong@rmq3/lab-federation-v1' } }), expect: 201)
    prepare(api.exchanges.declare(v, 'lab-federation.fed', json: topic), expect: 201)
    prepare(api.policies.set(v, 'lab-federation-fed', json: { pattern: '^lab-federation\.fed$', definition: { 'federation-upstream-set' => 'all' }, 'apply-to' => 'exchanges' }), expect: 201)
    state[:link] = eventually { api.federation_links.in_vhost(v).run.data.find { |l| l['upstream'] == 'lab-federation-up' && l['status'] == 'running' } }
    r = call(api.federation_links)
    check('federation_links: both upstreams', data(r)) { data(r).select { |l| l['vhost'] == v }.map { |l| l['upstream'] }.sort == %w[lab-federation-down lab-federation-up] }
  end

  example 'federation_links.in_vhost' do
    r = call(api.federation_links.in_vhost(v))
    check('federation_links.in_vhost: one running', data(r)) { data(r).any? { |l| l['status'] == 'running' } }
    check('federation_links: the link that cannot connect is down') { eventually { api.federation_links.down.run.data.any? { |l| l['vhost'] == v && l['upstream'] == 'lab-federation-down' } } }
  end

  example 'federation_links.down' do
    r = call(api.federation_links.down)
    check('federation_links.down: of this virtual host, only the one that cannot connect', data(r)) { data(r).select { |l| l['vhost'] == v }.map { |l| l['upstream'] } == ['lab-federation-down'] }
  end

  example 'federation_links.down_in_vhost' do
    r = call(api.federation_links.down_in_vhost(v))
    check('federation_links.down_in_vhost: the same', data(r)) { data(r).map { |l| l['upstream'] } == ['lab-federation-down'] }
  end

  example 'federation_links.restart' do
    call(api.federation_links.restart(v, state[:link]['id'], state[:link]['node']), expect: 204)
  end

  example 'parameters.clear' do
    prepare(api.parameters.set('federation-upstream-set', v, 'lab-federation-set', json: { value: [{ upstream: 'lab-federation-up' }] }), expect: 201)
    call(api.parameters.clear('federation-upstream-set', v, 'lab-federation-set'), expect: 204)
    prepare(api.parameters.show('federation-upstream-set', v, 'lab-federation-set'), expect: 404)
  end
end
