# frozen_string_literal: true

require_relative 'spec_helper'

# The members of a quorum queue: 5 calls of the recipe.
RSpec.describe 'rabbitmq: the members of a quorum queue', :aggregate_failures do
  state = {}

  def v = 'lab-quorum-v1'

  before(:context) do
    api.vhosts.create_or_update(v).run
    api.queues.declare(v, 'lab-quorum.qq', json: { durable: true, arguments: { 'x-queue-type' => 'quorum', 'x-quorum-initial-group-size' => 2 } }).run
  end

  after(:context) do
    remove_vhost(v)
  end

  example 'queues.quorum.status' do
    members = eventually { m = api.queues.quorum.status(v, 'lab-quorum.qq').run.data; m.size == 2 && m }
    r = call(api.queues.quorum.status(v, 'lab-quorum.qq'))
    check('queues.quorum.status: two members', data(r)) { data(r).size == 2 }
    state[:third] = ([n1, n2, n3] - Array(members).map { |m| m['Node Name'] }).first
  end

  example 'queues.quorum.add_replica' do
    call(api.queues.quorum.add_replica(v, 'lab-quorum.qq', json: { node: state[:third] }))
    check('queues.quorum.add_replica: three members') { eventually { api.queues.quorum.status(v, 'lab-quorum.qq').run.data.size == 3 } }
  end

  example 'queues.quorum.delete_replica' do
    call(api.queues.quorum.delete_replica(v, 'lab-quorum.qq', json: { node: state[:third] }), expect: 202)
    check('queues.quorum.delete_replica: two members') { eventually { api.queues.quorum.status(v, 'lab-quorum.qq').run.data.size == 2 } }
  end

  example 'queues.quorum.grow_on' do
    call(api.queues.quorum.grow_on(state[:third], json: { vhost_pattern: '^lab-quorum-v1$', queue_pattern: '^lab-quorum\.qq$', strategy: 'all' }))
    check('queues.quorum.grow_on: a member on that node') { eventually { api.queues.quorum.status(v, 'lab-quorum.qq').run.data.any? { |m| m['Node Name'] == state[:third] } } }
  end

  example 'queues.quorum.shrink_on' do
    call(api.queues.quorum.shrink_on(state[:third]), expect: 202)
    check('queues.quorum.shrink_on: no member on that node') { eventually { api.queues.quorum.status(v, 'lab-quorum.qq').run.data.none? { |m| m['Node Name'] == state[:third] } } }
  end
end
