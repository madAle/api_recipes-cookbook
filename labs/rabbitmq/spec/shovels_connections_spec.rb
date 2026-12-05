# frozen_string_literal: true

require_relative 'spec_helper'

# Shovels, runtime parameters, connections, channels and consumers: 24 calls of the recipe.
RSpec.describe 'rabbitmq: shovels, runtime parameters, connections, channels and consumers', :aggregate_failures do
  state = {}

  def v = 'lab-shovels-v1'

  before(:context) do
    api.vhosts.create_or_update(v).run
    api.users.create_or_update('lab-shovels-shovel', json: { password: password('lab-shovels-shovel'), tags: '' }).run
    [v, '/'].each { |vhost| api.permissions.set(vhost, 'lab-shovels-shovel', json: { configure: '.*', write: '.*', read: '.*' }).run }
  end

  after(:context) do
    quietly { api.shovels.delete(v, 'lab-shovels-sh').run }
    quietly { api.shovels.delete('/', 'lab-shovels-sh10').run }
    %w[lab-shovels.sh10.src lab-shovels.sh10.dst].each { |queue| quietly { api.queues.delete('/', queue).run } }
    remove_user('lab-shovels-shovel')
    remove_vhost(v)
  end

  example 'parameters.set shovel AMQP 0-9-1' do
    state[:shovel_uri] = "amqp://lab-shovels-shovel:#{password('lab-shovels-shovel')}@localhost"
    call(api.parameters.set('shovel', v, 'lab-shovels-sh', json: { value: { 'src-uri' => "#{state[:shovel_uri]}/lab-shovels-v1", 'src-queue' => 'lab-shovels.sh.src', 'dest-uri' => "#{state[:shovel_uri]}/lab-shovels-v1", 'dest-queue' => 'lab-shovels.sh.dst', 'ack-mode' => 'on-confirm' } }), expect: 201)
  end

  example 'parameters.set shovel AMQP 1.0 in /' do
    %w[lab-shovels.sh10.src lab-shovels.sh10.dst].each { |q| quietly { api.queues.declare('/', q, json: { durable: true }).run } }
    call(api.parameters.set('shovel', '/', 'lab-shovels-sh10', json: { value: { 'src-protocol' => 'amqp10', 'src-uri' => state[:shovel_uri], 'src-address' => '/queues/lab-shovels.sh10.src', 'dest-protocol' => 'amqp10', 'dest-uri' => state[:shovel_uri], 'dest-address' => '/queues/lab-shovels.sh10.dst' } }), expect: 201)
    check('shovels: both running') { eventually { api.shovels.run.data.select { |s| s['name'].start_with?('lab-shovels-sh') }.map { |s| s['state'] }.sort == %w[running running] } }
  end

  example 'shovels' do
    r = call(api.shovels)
    check('shovels: both listed', data(r)) { data(r).count { |s| s['name'].start_with?('lab-shovels-sh') } == 2 }
  end

  example 'shovels.in_vhost' do
    r = call(api.shovels.in_vhost(v))
    check('shovels.in_vhost: one', data(r)) { names(data(r)) == ['lab-shovels-sh'] }
  end

  example 'shovels.show' do
    r = call(api.shovels.show(v, 'lab-shovels-sh'))
    check('shovels.show: the definition, without the password', data(r)) { data(r)['name'] == 'lab-shovels-sh' && !r.body.to_s.include?(password('lab-shovels-shovel')) }
  end

  example 'parameters.of_component' do
    r = call(api.parameters.of_component('shovel'))
    check('parameters.of_component: both shovels', data(r)) { (%w[lab-shovels-sh lab-shovels-sh10] - names(data(r))).empty? }
  end

  example 'parameters.in_vhost' do
    r = call(api.parameters.in_vhost('shovel', v))
    check('parameters.in_vhost: one', data(r)) { names(data(r)) == ['lab-shovels-sh'] }
  end

  example 'parameters.show' do
    r = call(api.parameters.show('shovel', v, 'lab-shovels-sh'))
    check('parameters.show: the shovel', data(r)) { data(r).dig('value', 'src-queue') == 'lab-shovels.sh.src' }
  end

  example 'parameters' do
    r = call(api.parameters)
    check('parameters: the list holds them', data(r)) { data(r).count { |p| p['component'] == 'shovel' } >= 2 }
  end

  example 'connections with pagination' do
    prepare(api.exchanges.publish(v, 'amq.default', json: { properties: {}, routing_key: 'lab-shovels.sh.src', payload: 'moved', payload_encoding: 'string' }))
    check('the shovel moved the message') { eventually { api.queues.show(v, 'lab-shovels.sh.dst').run.data['messages'] == 1 } }
    state[:conns] = eventually(60) do
      l = api.connections.run.data.select { |c| c['user'] == 'lab-shovels-shovel' }
      l.size >= 4 && l.any? { |c| c['protocol'] == 'AMQP 0-9-1' && c['vhost'] == v } && l.any? { |c| c['protocol'] == 'AMQP 1-0' } && l
    end
    r = call(api.connections(params: { page: 1, page_size: 2 }))
    check('connections: a page of two', data(r)) { page?(data(r)) && data(r)['items'].size == 2 }
  end

  example 'connections with columns' do
    r = call(api.connections(params: { columns: 'name,user,protocol' }))
    check('connections: three columns', data(r)) { data(r).all? { |c| c.keys.sort == %w[name protocol user] } }
  end

  example 'connections.of_user' do
    r = call(api.connections.of_user('lab-shovels-shovel'))
    check('connections.of_user: the four connections of the shovels', data(r)) { data(r).size >= 4 }
  end

  example 'connections.show with data_rates_age' do
    state[:amqp091] = Array(state[:conns]).find { |c| c['protocol'] == 'AMQP 0-9-1' && c['vhost'] == v } || {}
    state[:amqp10] = Array(state[:conns]).find { |c| c['protocol'] == 'AMQP 1-0' } || {}
    r = call(api.connections.show(state[:amqp091]['name'], params: { data_rates_age: 60, data_rates_incr: 5 }))
    check('connections.show: a name with spaces and ->, and samples', data(r)) { data(r)['name'] == state[:amqp091]['name'] && data(r).dig('recv_oct_details', 'samples').is_a?(Array) }
  end

  example 'connections.channels' do
    r = call(api.connections.channels(state[:amqp091]['name']))
    state[:channel] = data(r)&.first
    check('connections.channels: one channel') { state[:channel] && state[:channel]['name'].include?(' (1)') }
  end

  example 'connections.sessions of an AMQP 1.0 connection' do
    r = call(api.connections.sessions(state[:amqp10]['name']))
    check('connections.sessions: a session', data(r)) { data(r).is_a?(Array) && !data(r).empty? }
  end

  example 'channels with pagination' do
    r = call(api.channels(params: { page: 1, page_size: 1 }))
    check('channels: a page of one', data(r)) { page?(data(r)) && data(r)['items'].size == 1 }
  end

  example 'channels.show' do
    r = call(api.channels.show(state[:channel]['name']))
    check('channels.show: the channel', data(r)) { data(r)['name'] == state[:channel]['name'] }
  end

  example 'vhosts.connections' do
    r = call(api.vhosts.connections(v))
    check('vhosts.connections: two', data(r)) { data(r).size == 2 }
  end

  example 'vhosts.channels' do
    r = call(api.vhosts.channels(v))
    check('vhosts.channels: two', data(r)) { data(r).size == 2 }
  end

  example 'consumers' do
    r = call(api.consumers)
    check('consumers: the consumer of the shovel', data(r)) { data(r).any? { |c| c.dig('queue', 'name') == 'lab-shovels.sh.src' } }
  end

  example 'consumers.in_vhost' do
    r = call(api.consumers.in_vhost(v))
    check('consumers.in_vhost: one', data(r)) { data(r).size == 1 }
  end

  example 'users.queues' do
    r = call(api.users.queues('lab-shovels-shovel'))
    check('users.queues: the queue that the shovel declared', data(r)) { names(data(r)).include?('lab-shovels.sh.src') }
  end

  example 'connections.close with X-Reason' do
    call(api.connections.close(state[:amqp091]['name'], headers: { 'X-Reason' => 'api_recipes test' }), expect: 204)
    check('connections.close: gone') { eventually { api.connections.of_user('lab-shovels-shovel').run.data.none? { |c| c['name'] == state[:amqp091]['name'] } } }
  end

  example 'connections.close_all_of_user' do
    before = names(api.connections.of_user('lab-shovels-shovel').run.data)
    call(api.connections.close_all_of_user('lab-shovels-shovel', headers: { 'X-Reason' => 'api_recipes test' }), expect: 204)
    check('connections.close_all_of_user: the old ones gone') { eventually { (names(api.connections.of_user('lab-shovels-shovel').run.data) & before).empty? } }
  end

  example 'shovels.restart' do
    call(api.shovels.restart(v, 'lab-shovels-sh'), expect: 204)
    check('shovels.restart: running again') { eventually { api.shovels.in_vhost(v).run.data.first['state'] == 'running' } }
  end

  example 'shovels.delete' do
    call(api.shovels.delete(v, 'lab-shovels-sh'), expect: 204)
  end

  example 'parameters.show of the deleted shovel' do
    call(api.parameters.show('shovel', v, 'lab-shovels-sh'), expect: 404)
    quietly { api.shovels.delete('/', 'lab-shovels-sh10').run }
  end
end
