# frozen_string_literal: true

require_relative 'spec_helper'

# Health checks: 20 calls of the recipe.
RSpec.describe 'rabbitmq: health checks', :aggregate_failures do
  def v = 'lab-health-v1'

  before(:context) do
    api.vhosts.create_or_update(v).run
  end

  after(:context) do
    remove_vhost(v)
  end

  example 'health_checks: the checks that answer ok' do
    [['alarms', api.health_checks.alarms], ['local_alarms', api.health_checks.local_alarms], ['metadata_store_initialized', api.health_checks.metadata_store_initialized],
     ['metadata_store_initialized_with_data', api.health_checks.metadata_store_initialized_with_data], ['virtual_hosts', api.health_checks.virtual_hosts],
     ['is_in_service', api.health_checks.is_in_service], ['below_node_connection_limit', api.health_checks.below_node_connection_limit],
     ['ready_to_serve_clients', api.health_checks.ready_to_serve_clients], ['reached_target_cluster_size', api.health_checks.reached_target_cluster_size],
     ['quorum_queues_without_elected_leaders', api.health_checks.quorum_queues_without_elected_leaders],
     ['quorum_queues_without_elected_leaders_matching', api.health_checks.quorum_queues_without_elected_leaders_matching('^lab-health\.')],
     ['quorum_queues_without_elected_leaders_in_vhost', api.health_checks.quorum_queues_without_elected_leaders_in_vhost(v)],
     ['quorum_queues_without_elected_leaders_in_vhost_matching', api.health_checks.quorum_queues_without_elected_leaders_in_vhost_matching(v, '^lab-health\.')],
     ['certificate_expiration', api.health_checks.certificate_expiration(1, 'weeks')], ['port_listener', api.health_checks.port_listener(5672)],
     ['protocol_listener', api.health_checks.protocol_listener('amqp091')], ['protocol_listener with two protocols', api.health_checks.protocol_listener('amqp091,amqp10')]].each do |label, endpoint|
      r = call(endpoint)
      check("health_checks.#{label}: ok") { data(r)['status'] == 'ok' }
    end
  end

  example 'health_checks.node_is_quorum_critical' do
    r = call(api.health_checks.node_is_quorum_critical, expect: [200, 503])
    check('health_checks.node_is_quorum_critical: an answer', data(r)) { %w[ok failed].include?(data(r)['status']) }
  end

  example 'health_checks.port_listener on a closed port' do
    r = call(api.health_checks.port_listener(1), expect: 503)
    check('health_checks.port_listener: failed', data(r)) { data(r)['status'] == 'failed' }
  end

  example 'health_checks.protocol_listener of an unknown protocol' do
    call(api.health_checks.protocol_listener('nope'), expect: 503)
  end

  example 'node_health_check' do
    r = call(api.node_health_check)
    check('node_health_check: ok', data(r)) { data(r)['status'] == 'ok' }
  end

  example 'node_health_check.on_node' do
    r = call(api.node_health_check.on_node(n2))
    check('node_health_check.on_node: ok', data(r)) { data(r)['status'] == 'ok' }
  end

  example 'aliveness_test' do
    r = call(api.aliveness_test(v))
    check('aliveness_test: ok', data(r)) { data(r)['status'] == 'ok' }
  end
end
