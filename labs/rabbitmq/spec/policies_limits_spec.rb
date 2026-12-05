# frozen_string_literal: true

require_relative 'spec_helper'

# Policies, operator policies, limits of a virtual host and global parameters: 18 calls of the recipe.
RSpec.describe 'rabbitmq: policies, operator policies, limits of a virtual host and global parameters', :aggregate_failures do
  def v = 'lab-policies-v1'

  before(:context) do
    api.vhosts.create_or_update(v).run
    api.queues.declare(v, 'lab-policies.q1', json: { durable: true, arguments: { 'x-queue-type' => 'classic' } }).run
  end

  after(:context) do
    quietly { api.global_parameters.clear('lab-policies_param').run }
    remove_vhost(v)
  end

  example 'policies.set' do
    call(api.policies.set(v, 'lab-policies-pol', json: { pattern: '^lab-policies\.q1$', definition: { 'max-length' => 100 }, priority: 1, 'apply-to' => 'queues' }), expect: 201)
  end

  example 'policies.show' do
    r = call(api.policies.show(v, 'lab-policies-pol'))
    check('policies.show: the definition', data(r)) { data(r).dig('definition', 'max-length') == 100 }
    check('policies: applied to the queue') { eventually { api.queues.show(v, 'lab-policies.q1').run.data['policy'] == 'lab-policies-pol' } }
  end

  example 'policies.in_vhost' do
    r = call(api.policies.in_vhost(v))
    check('policies.in_vhost: one', data(r)) { names(data(r)) == ['lab-policies-pol'] }
  end

  example 'policies' do
    r = call(api.policies)
    check('policies: the list holds it', data(r)) { names(data(r)).include?('lab-policies-pol') }
  end

  example 'policies.clear' do
    call(api.policies.clear(v, 'lab-policies-pol'), expect: 204)
  end

  example 'operator_policies.set' do
    call(api.operator_policies.set(v, 'lab-policies-op', json: { pattern: '^lab-policies\.q1$', definition: { 'max-length' => 1000 }, priority: 1, 'apply-to' => 'queues' }), expect: 201)
  end

  example 'operator_policies.show' do
    r = call(api.operator_policies.show(v, 'lab-policies-op'))
    check('operator_policies.show: the definition', data(r)) { data(r).dig('definition', 'max-length') == 1000 }
    check('operator_policies: applied to the queue') { eventually { api.queues.show(v, 'lab-policies.q1').run.data['operator_policy'] == 'lab-policies-op' } }
  end

  example 'operator_policies.in_vhost' do
    r = call(api.operator_policies.in_vhost(v))
    check('operator_policies.in_vhost: one', data(r)) { names(data(r)) == ['lab-policies-op'] }
  end

  example 'operator_policies' do
    r = call(api.operator_policies)
    check('operator_policies: the list holds it', data(r)) { names(data(r)).include?('lab-policies-op') }
  end

  example 'operator_policies.clear' do
    call(api.operator_policies.clear(v, 'lab-policies-op'), expect: 204)
  end

  example 'vhost_limits.set' do
    call(api.vhost_limits.set(v, 'max-queues', json: { value: 100 }), expect: 204)
  end

  example 'vhost_limits.of_vhost' do
    r = call(api.vhost_limits.of_vhost(v))
    check('vhost_limits.of_vhost: the limit', data(r)) { data(r).first.dig('value', 'max-queues') == 100 }
  end

  example 'vhost_limits' do
    r = call(api.vhost_limits)
    check('vhost_limits: the list holds it', data(r)) { data(r).any? { |l| l['vhost'] == v } }
  end

  example 'vhost_limits.clear' do
    call(api.vhost_limits.clear(v, 'max-queues'), expect: 204)
  end

  example 'global_parameters.set' do
    call(api.global_parameters.set('lab-policies_param', json: { value: { 'a' => 1 } }), expect: 201)
  end

  example 'global_parameters.show' do
    r = call(api.global_parameters.show('lab-policies_param'))
    check('global_parameters.show: the value', data(r)) { data(r)['value'] == { 'a' => 1 } }
  end

  example 'global_parameters' do
    r = call(api.global_parameters)
    check('global_parameters: the list holds it', data(r)) { names(data(r)).include?('lab-policies_param') }
  end

  example 'global_parameters.clear' do
    call(api.global_parameters.clear('lab-policies_param'), expect: 204)
  end
end
