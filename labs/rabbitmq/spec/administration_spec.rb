# frozen_string_literal: true

require_relative 'spec_helper'

# Feature flags, authentication attempts, login, statistics and top: 16 calls of the recipe.
RSpec.describe 'rabbitmq: feature flags, authentication attempts, login, statistics and top', :aggregate_failures do
  state = {}

  before(:context) do
    api.users.create_or_update('lab-admin-u1', json: { password: password('lab-admin-u1'), tags: 'management' }).run
  end

  after(:context) do
    remove_user('lab-admin-u1')
  end

  example 'feature_flags' do
    r = call(api.feature_flags)
    state[:enabled] = data(r)&.find { |f| f['state'] == 'enabled' && f['stability'] == 'stable' }
    check('feature_flags: enabled flags') { state[:enabled] }
  end

  example 'feature_flags.enable of an enabled flag' do
    call(api.feature_flags.enable(state[:enabled]['name'], json: {}), expect: 204)
  end

  example 'deprecated_features' do
    r = call(api.deprecated_features)
    check('deprecated_features: a list', data(r)) { data(r).is_a?(Array) && !data(r).empty? }
  end

  example 'deprecated_features.used' do
    r = call(api.deprecated_features.used)
    check('deprecated_features.used: a list', data(r)) { data(r).is_a?(Array) }
  end

  example 'auth.attempts' do
    r = call(api.auth.attempts(n1))
    check('auth.attempts: by protocol', data(r)) { data(r).any? { |a| a['protocol'] == 'http' && a['auth_attempts'].to_i.positive? } }
  end

  example 'auth.attempts_by_source' do
    r = call(api.auth.attempts_by_source(n1))
    check('auth.attempts_by_source: a list', data(r)) { data(r).is_a?(Array) }
  end

  example 'auth.clear_attempts' do
    call(api.auth.clear_attempts(n1), expect: 204)
  end

  example 'auth.clear_attempts_by_source' do
    call(api.auth.clear_attempts_by_source(n1), expect: 204)
  end

  example 'login' do
    r = call(api.login(form: { username: 'lab-admin-u1', password: password('lab-admin-u1') }))
    check('login: a token and the user', data(r)) { data(r).dig('user', 'name') == 'lab-admin-u1' && data(r).dig('token', 'type') }
  end

  example 'login with a wrong password' do
    call(api.login(form: { username: 'lab-admin-u1', password: 'not-the-password' }), expect: 401)
  end

  example 'logout' do
    call(api.logout)
  end

  example 'rebalance_queues' do
    call(api.rebalance_queues, expect: 204)
  end

  example 'reset_stats' do
    call(api.reset_stats, expect: 204)
  end

  example 'reset_stats.on_node' do
    call(api.reset_stats.on_node(n2), expect: 204)
  end

  example 'top.processes' do
    r = call(api.top.processes(n1))
    check('top.processes: processes', data(r)) { data(r)['processes'].is_a?(Array) }
  end

  # The top plugin lists the largest first by default; sort_reverse=true
  # reverses that order, so the smallest come first.
  example 'top.processes with sort and row_count: the largest first' do
    r = call(api.top.processes(n1, params: { sort: 'memory', row_count: 3 }))
    state[:procs] = data(r)&.fetch('processes')
    check('top.processes: three, the largest first') { state[:procs].size == 3 && state[:procs].map { |p| p['memory'] } == state[:procs].map { |p| p['memory'] }.sort.reverse }
  end

  example 'top.processes with sort, sort_reverse and row_count: the smallest first' do
    r = call(api.top.processes(n1, params: { sort: 'memory', sort_reverse: true, row_count: 3 }))
    smallest = data(r)&.fetch('processes')
    check('top.processes: three, the smallest first, smaller than the largest') do
      sizes = smallest.map { |p| p['memory'] }
      smallest.size == 3 && sizes == sizes.sort && sizes.last < state[:procs].first['memory']
    end
  end

  example 'top.ets_tables with row_count' do
    r = call(api.top.ets_tables(n1, params: { row_count: 2 }))
    check('top.ets_tables: two tables', data(r)) { data(r)['ets_tables'].size == 2 }
  end

  example 'top.process' do
    r = call(api.top.process(state[:procs].first['pid']))
    check('top.process: a pid with < @ . >', data(r)) { data(r)['pid'] == state[:procs].first['pid'] }
  end
end
