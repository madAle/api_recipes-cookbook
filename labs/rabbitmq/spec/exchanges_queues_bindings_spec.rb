# frozen_string_literal: true

require_relative 'spec_helper'

# Exchanges, queues, bindings and messages: 28 calls of the recipe.
RSpec.describe 'rabbitmq: exchanges, queues, bindings and messages', :aggregate_failures do
  state = {}

  def v = 'lab-messaging-v1'

  before(:context) do
    api.vhosts.create_or_update(v).run
  end

  after(:context) do
    remove_vhost(v)
  end

  example 'exchanges.declare' do
    state[:topic] = { type: 'topic', durable: true, auto_delete: false, internal: false, arguments: {} }
    call(api.exchanges.declare(v, 'lab-messaging.in', json: state[:topic]), expect: 201)
  end

  example 'exchanges.declare again' do
    call(api.exchanges.declare(v, 'lab-messaging.in', json: state[:topic]), expect: 204)
  end

  example 'exchanges.declare with another type is refused' do
    call(api.exchanges.declare(v, 'lab-messaging.in', json: state[:topic].merge(type: 'fanout')), expect: 400)
  end

  example 'exchanges.declare fanout' do
    call(api.exchanges.declare(v, 'lab-messaging.fan', json: state[:topic].merge(type: 'fanout')), expect: 201)
  end

  example 'exchanges.show' do
    r = call(api.exchanges.show(v, 'lab-messaging.in'))
    check('exchanges.show: a topic exchange') { data(r)['type'] == 'topic' }
  end

  example 'exchanges.show of the default exchange' do
    r = call(api.exchanges.show(v, 'amq.default'))
    check('exchanges.show: amq.default is the exchange without a name') { data(r)['name'] == '' }
  end

  example 'queues.declare classic' do
    call(api.queues.declare(v, 'lab-messaging.q1', json: { durable: true, arguments: { 'x-queue-type' => 'classic' } }), expect: 201)
  end

  example 'queues.declare again' do
    call(api.queues.declare(v, 'lab-messaging.q1', json: { durable: true, arguments: { 'x-queue-type' => 'classic' } }), expect: 204)
  end

  example 'queues.declare with other arguments is refused' do
    call(api.queues.declare(v, 'lab-messaging.q1', json: { durable: true, arguments: { 'x-max-length' => 5 } }), expect: 400)
  end

  example 'queues.declare quorum' do
    call(api.queues.declare(v, 'lab-messaging.qq', json: { durable: true, arguments: { 'x-queue-type' => 'quorum', 'x-quorum-initial-group-size' => 2 } }), expect: 201)
  end

  example 'queues.declare stream' do
    call(api.queues.declare(v, 'lab-messaging.st', json: { durable: true, arguments: { 'x-queue-type' => 'stream' } }), expect: 201)
  end

  example 'queues.declare with a space, a slash, # ? and %' do
    state[:odd] = 'lab-messaging q/odd#?%'
    call(api.queues.declare(v, state[:odd], json: { durable: true }), expect: 201)
  end

  example 'queues.show of that name' do
    r = call(api.queues.show(v, state[:odd]))
    check('queues.show: the name comes back as it was given') { data(r)['name'] == state[:odd] }
  end

  example 'queues.delete of that name' do
    call(api.queues.delete(v, state[:odd]), expect: 204)
  end

  example 'bindings.exchange_to_queue.create' do
    r = call(api.bindings.exchange_to_queue(v, 'lab-messaging.in', 'lab-messaging.q1').create(json: { routing_key: 'lab-messaging.#', arguments: { 'x-ar' => 'yes' } }), expect: 201)
    check('bindings create: a Location relative to the request') { r.headers['Location'].to_s.start_with?('lab-messaging.q1/lab-messaging.%2523~') }
  end

  example 'bindings.exchange_to_exchange.create' do
    call(api.bindings.exchange_to_exchange(v, 'lab-messaging.in', 'lab-messaging.fan').create(json: { routing_key: 'lab-messaging.#' }), expect: 201)
  end

  example 'bindings create without a body is refused' do
    call(api.bindings.exchange_to_queue(v, 'lab-messaging.fan', 'lab-messaging.q1').create, expect: 415)
  end

  example 'bindings.exchange_to_queue.create from fanout' do
    call(api.bindings.exchange_to_queue(v, 'lab-messaging.fan', 'lab-messaging.q1').create(json: {}), expect: 201)
  end

  example 'bindings.exchange_to_queue' do
    r = call(api.bindings.exchange_to_queue(v, 'lab-messaging.in', 'lab-messaging.q1'))
    state[:q_props] = data(r)&.first&.fetch('properties_key')
    check('bindings.exchange_to_queue: properties_key is already encoded') { state[:q_props].start_with?('lab-messaging.%23~') }
  end

  example 'bindings.exchange_to_queue.show' do
    r = call(api.bindings.exchange_to_queue(v, 'lab-messaging.in', 'lab-messaging.q1').show(state[:q_props]))
    check('bindings.exchange_to_queue.show: the binding') { data(r)['routing_key'] == 'lab-messaging.#' && data(r)['arguments'] == { 'x-ar' => 'yes' } }
  end

  example 'bindings.exchange_to_queue.show with ~ in the routing key: props as the list gives it, then decoded' do
    api.queues.declare(v, 'lab-messaging.tilde', json: { durable: true }).run
    tilde = api.bindings.exchange_to_queue(v, 'amq.direct', 'lab-messaging.tilde')
    tilde.create(json: { routing_key: 'a~b' }).run
    props = tilde.run.data.first['properties_key']
    check('bindings.exchange_to_queue: ~ is encoded in properties_key') { props == 'a%7Eb' }
    call(tilde.show(props))
    call(tilde.show('a~b'), expect: 404)
  end

  # A defect of RabbitMQ 4.4.1: the binding is made, and the lists that hold it
  # answer 500 until the queue is deleted.
  example 'bindings with ~ in the routing key and arguments: RabbitMQ 4.4.1 answers 500, and so do the lists that hold it' do
    tilde = api.bindings.exchange_to_queue(v, 'amq.direct', 'lab-messaging.tilde')
    call(tilde.create(json: { routing_key: 'a~b', arguments: { 'x-ar' => 'yes' } }), expect: 500)
    call(tilde, expect: 500)
    call(api.bindings.in_vhost(v), expect: 500)
    call(api.bindings, expect: 500)
  ensure
    quietly { api.queues.delete(v, 'lab-messaging.tilde').run }
    check('bindings.in_vhost: answers again once the queue is gone') { eventually { api.bindings.in_vhost(v).run.code == 200 } }
  end

  example 'bindings.exchange_to_exchange' do
    r = call(api.bindings.exchange_to_exchange(v, 'lab-messaging.in', 'lab-messaging.fan'))
    state[:e_props] = data(r)&.first&.fetch('properties_key')
  end

  example 'bindings.exchange_to_exchange.show' do
    r = call(api.bindings.exchange_to_exchange(v, 'lab-messaging.in', 'lab-messaging.fan').show(state[:e_props]))
    check('bindings.exchange_to_exchange.show: the binding') { data(r)['destination_type'] == 'exchange' }
  end

  example 'exchanges.bindings_as_source' do
    r = call(api.exchanges.bindings_as_source(v, 'lab-messaging.in'))
    check('exchanges.bindings_as_source: two') { data(r).size == 2 }
  end

  example 'exchanges.bindings_as_destination' do
    r = call(api.exchanges.bindings_as_destination(v, 'lab-messaging.fan'))
    check('exchanges.bindings_as_destination: one') { data(r).size == 1 }
  end

  example 'queues.bindings' do
    r = call(api.queues.bindings(v, 'lab-messaging.q1'))
    check('queues.bindings: the default binding and two') { data(r).size == 3 }
  end

  example 'bindings' do
    r = call(api.bindings)
    check('bindings: the list holds them') { data(r).count { |b| b['vhost'] == v && b['source'].start_with?('lab-messaging.') } == 3 }
  end

  example 'bindings.in_vhost' do
    r = call(api.bindings.in_vhost(v))
    check('bindings.in_vhost: three, and the default ones') { data(r).count { |b| b['source'].start_with?('lab-messaging.') } == 3 }
  end

  example 'exchanges.delete with if-unused while bound' do
    call(api.exchanges.delete(v, 'lab-messaging.fan', params: { 'if-unused' => true }), expect: 400)
  end

  example 'exchanges.publish' do
    r = call(api.exchanges.publish(v, 'lab-messaging.in', json: { properties: { delivery_mode: 2, headers: { 'x-test' => 'yes' } }, routing_key: 'lab-messaging.one', payload: 'hello world', payload_encoding: 'string' }))
    check('exchanges.publish: routed') { data(r) == { 'routed' => true } }
  end

  example 'exchanges.publish base64 to amq.default' do
    r = call(api.exchanges.publish(v, 'amq.default', json: { properties: {}, routing_key: 'lab-messaging.q1', payload: ['second'].pack('m0'), payload_encoding: 'base64' }))
    check('exchanges.publish: routed by the default exchange') { data(r)['routed'] == true }
  end

  example 'exchanges.publish unroutable' do
    r = call(api.exchanges.publish(v, 'lab-messaging.in', json: { properties: {}, routing_key: 'nobody', payload: 'x', payload_encoding: 'string' }))
    check('exchanges.publish: not routed') { data(r)['routed'] == false }
  end

  example 'queues.get_messages with truncate' do
    messages = eventually { m = api.queues.show(v, 'lab-messaging.q1').run.data['messages']; m == 2 && m }
    check('queues.show: two messages; the one routed twice to the queue arrives once') { messages == 2 }
    r = call(api.queues.get_messages(v, 'lab-messaging.q1', json: { count: 1, ackmode: 'ack_requeue_true', encoding: 'auto', truncate: 5 }))
    check('queues.get_messages: the payload cut at 5 bytes') { m = data(r).first; m['payload'] == 'hello' && m['payload_bytes'] == 11 && m.dig('properties', 'headers', 'x-test') == 'yes' }
  end

  example 'queues.get_messages base64' do
    r = call(api.queues.get_messages(v, 'lab-messaging.q1', json: { count: 3, ackmode: 'reject_requeue_true', encoding: 'base64' }))
    check('queues.get_messages: base64') { data(r).size == 2 && data(r).all? { |m| m['payload_encoding'] == 'base64' } }
  end

  example 'queues.delete with if-empty while not empty' do
    call(api.queues.delete(v, 'lab-messaging.q1', params: { 'if-empty' => true }), expect: 400)
  end

  example 'queues.get_messages that removes one' do
    r = call(api.queues.get_messages(v, 'lab-messaging.q1', json: { count: 1, ackmode: 'ack_requeue_false', encoding: 'auto' }))
    check('queues.get_messages: one message taken') { data(r).size == 1 && eventually { api.queues.show(v, 'lab-messaging.q1').run.data['messages'] == 1 } }
  end

  example 'queues.show with lengths_age and msg_rates_age' do
    r = call(api.queues.show(v, 'lab-messaging.q1', params: { lengths_age: 60, lengths_incr: 5, msg_rates_age: 60, msg_rates_incr: 5 }))
    check('queues.show: samples of length and of rates') { data(r).dig('messages_details', 'samples').is_a?(Array) }
  end

  example 'queues.purge' do
    call(api.queues.purge(v, 'lab-messaging.q1'), expect: 204)
    check('queues.purge: no message left') { api.queues.get_messages(v, 'lab-messaging.q1', json: { count: 5, ackmode: 'ack_requeue_true', encoding: 'auto' }).run.data.empty? }
  end

  example 'queues.action' do
    call(api.queues.action(v, 'lab-messaging.q1', json: { action: 'sync' }), expect: 400)
  end

  example 'queues with pagination' do
    r = call(api.queues(params: { page: 1, page_size: 2, name: '^lab-messaging\.', use_regex: true, pagination: true }))
    check('queues: a page of two') { page?(data(r)) && data(r)['items'].size == 2 && data(r)['filtered_count'] >= 3 }
  end

  example 'queues with disable_stats and enable_queue_totals' do
    r = call(api.queues(params: { disable_stats: true, enable_queue_totals: true }))
    check('queues: totals without statistics') { q = data(r).find { |x| x['name'] == 'lab-messaging.q1' }; q.key?('messages') && !q.key?('message_stats') }
  end

  example 'queues.detailed' do
    r = call(api.queues.detailed(params: { columns: 'name,vhost,type' }))
    check('queues.detailed: columns') { data(r).select { |q| q['vhost'] == v }.map { |q| q['type'] }.sort == %w[classic quorum stream] }
  end

  example 'queues.in_vhost with sort and columns' do
    r = call(api.queues.in_vhost(v, params: { sort: 'name', sort_reverse: true, columns: 'name' }))
    check('queues.in_vhost: names in reverse order') { l = names(data(r)); l == l.sort.reverse && l.include?('lab-messaging.qq') }
  end

  example 'exchanges with pagination' do
    r = call(api.exchanges(params: { page: 1, page_size: 100, name: '^lab-messaging\.', use_regex: true }))
    check('exchanges: a page with lab-messaging.in and lab-messaging.fan') { page?(data(r)) && names(data(r)['items']).sort == %w[lab-messaging.fan lab-messaging.in] }
  end

  example 'exchanges.in_vhost with columns' do
    r = call(api.exchanges.in_vhost(v, params: { columns: 'name,type' }))
    check('exchanges.in_vhost: name and type') { data(r).all? { |e| e.keys.sort == %w[name type] } }
  end

  example 'bindings.exchange_to_queue.delete' do
    call(api.bindings.exchange_to_queue(v, 'lab-messaging.in', 'lab-messaging.q1').delete(state[:q_props]), expect: 204)
  end

  example 'bindings.exchange_to_exchange.delete' do
    call(api.bindings.exchange_to_exchange(v, 'lab-messaging.in', 'lab-messaging.fan').delete(state[:e_props]), expect: 204)
    check('bindings: what is left') { api.bindings.in_vhost(v).run.data.count { |b| b['source'] == 'lab-messaging.in' } == 0 }
  end

  example 'queues.delete with if-unused' do
    call(api.queues.delete(v, 'lab-messaging.q1', params: { 'if-unused' => true }), expect: 204)
  end

  example 'exchanges.delete' do
    call(api.exchanges.delete(v, 'lab-messaging.fan'), expect: 204)
  end
end
