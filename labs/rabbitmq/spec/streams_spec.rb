# frozen_string_literal: true

require_relative 'spec_helper'

# Stream connections, publishers, consumers and super streams: 13 calls of the recipe.
RSpec.describe 'rabbitmq: stream connections, publishers, consumers and super streams', :aggregate_failures do
  state = {}

  def v = 'lab-streams-v1'

  before(:context) do
    client = stream_client
    raise "compose.yml and this file disagree on the stream client: #{client.slice(:user, :vhost)}" unless client[:user] == 'lab-streams-stream' && client[:vhost] == v
    api.vhosts.create_or_update(v).run
    api.users.create_or_update(client[:user], json: { password: secret(client[:password]), tags: '' }).run
    api.permissions.set(v, client[:user], json: { configure: '.*', write: '.*', read: '.*' }).run
  end

  after(:context) do
    quietly { lab.compose.stop('stream-client', profile: 'clients') }
    remove_user('lab-streams-stream')
    remove_vhost(v)
  end

  example 'streams.connections' do
    lab.compose.start('stream-client', profile: 'clients')
    sconns = eventually(90) { l = api.streams.connections.in_vhost(v).run.data; l.size >= 2 && l.all? { |c| c['name'] } && l }
    r = call(api.streams.connections)
    check('streams.connections: the connections of the client', data(r)) { data(r).count { |c| c['vhost'] == v } >= 2 }
  end

  example 'streams.connections.in_vhost' do
    r = call(api.streams.connections.in_vhost(v))
    check('streams.connections.in_vhost: the same', data(r)) { data(r).size >= 2 }
  end

  example 'streams.connections.show' do
    state[:pub_conn] = eventually(60) { api.streams.publishers.in_vhost(v).run.data.first&.dig('connection_details', 'name') }
    state[:con_conn] = eventually(60) { api.streams.consumers.in_vhost(v).run.data.first&.dig('connection_details', 'name') }
    r = call(api.streams.connections.show(v, state[:pub_conn]))
    check('streams.connections.show: the connection', data(r)) { data(r)['name'] == state[:pub_conn] }
  end

  example 'streams.connections.publishers' do
    r = call(api.streams.connections.publishers(v, state[:pub_conn]))
    check('streams.connections.publishers: one', data(r)) { data(r).size == 1 }
  end

  example 'streams.connections.consumers' do
    r = call(api.streams.connections.consumers(v, state[:con_conn]))
    check('streams.connections.consumers: one', data(r)) { data(r).size == 1 }
  end

  example 'streams.publishers' do
    r = call(api.streams.publishers)
    check('streams.publishers: one of this virtual host', data(r)) { data(r).count { |p| p.dig('queue', 'vhost') == v } == 1 }
  end

  example 'streams.publishers.in_vhost' do
    r = call(api.streams.publishers.in_vhost(v))
    check('streams.publishers.in_vhost: one', data(r)) { data(r).size == 1 }
  end

  example 'streams.publishers.of_stream' do
    r = call(api.streams.publishers.of_stream(v, 'lab-streams.perf'))
    check('streams.publishers.of_stream: one', data(r)) { data(r).size == 1 }
  end

  example 'streams.consumers' do
    r = call(api.streams.consumers)
    check('streams.consumers: one of this virtual host', data(r)) { data(r).count { |c| c.dig('queue', 'vhost') == v } == 1 }
  end

  example 'streams.consumers.in_vhost' do
    r = call(api.streams.consumers.in_vhost(v))
    check('streams.consumers.in_vhost: one', data(r)) { data(r).size == 1 }
  end

  example 'streams.tracking' do
    eventually(60) { api.streams.tracking(v, 'lab-streams.perf').run.data.dig('offsets').to_h.any? }
    r = call(api.streams.tracking(v, 'lab-streams.perf'))
    check('streams.tracking: offsets and writers', data(r)) { data(r).key?('offsets') && data(r).key?('writers') }
  end

  example 'streams.tracking with type offset' do
    r = call(api.streams.tracking(v, 'lab-streams.perf', params: { type: 'offset' }))
    check('streams.tracking: only offsets', data(r)) { data(r).keys.none? { |k| k == 'writers' } && data(r).to_s.include?('lab-streams-consumer') }
  end

  example 'streams.tracking with type writer' do
    r = call(api.streams.tracking(v, 'lab-streams.perf', params: { type: 'writer' }))
    check('streams.tracking: only writers', data(r)) { data(r).keys.none? { |k| k == 'offsets' } && data(r).to_s.include?('lab-streams-producer') }
  end

  example 'streams.connections.close with X-Reason' do
    call(api.streams.connections.close(v, state[:con_conn], headers: { 'X-Reason' => 'api_recipes test' }), expect: 204)
    check('streams.connections.close: gone') { eventually { api.streams.connections.in_vhost(v).run.data.none? { |c| c['name'] == state[:con_conn] } } }
  end

  example 'streams.create_super_stream with partitions' do
    lab.compose.stop('stream-client', profile: 'clients')
    call(api.streams.create_super_stream(v, 'lab-streams.super', json: { partitions: 3 }), expect: 204)
    check('streams.create_super_stream: three streams') { %w[lab-streams.super-0 lab-streams.super-1 lab-streams.super-2].all? { |q| api.queues.show(v, q).run.data['type'] == 'stream' } }
  end

  example 'streams.create_super_stream with binding keys' do
    call(api.streams.create_super_stream(v, 'lab-streams.super2', json: { 'binding-keys' => 'eu,us' }), expect: 204)
    check('streams.create_super_stream: one stream per key') { %w[lab-streams.super2-eu lab-streams.super2-us].all? { |q| api.queues.show(v, q).run.data['type'] == 'stream' } }
  end
end
