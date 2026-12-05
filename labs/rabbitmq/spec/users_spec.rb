# frozen_string_literal: true

require_relative 'spec_helper'

# Users, permissions, topic permissions and limits of a user: 24 calls of the recipe.
RSpec.describe 'rabbitmq: users, permissions, topic permissions and limits of a user', :aggregate_failures do
  state = {}

  def v = 'lab-users-v1'

  before(:context) do
    api.vhosts.create_or_update(v).run
  end

  after(:context) do
    %w[lab-users-u1 lab-users-u2 lab-users-u3].each { |name| remove_user(name) }
    remove_vhost(v)
  end

  example 'auth.hash_password' do
    r = call(api.auth.hash_password(json: { password: password('lab-users-u2') }))
    state[:hash] = data(r)&.fetch('ok')
    check('auth.hash_password: a hash') { state[:hash].is_a?(String) && state[:hash].size > 20 }
  end

  example 'users.create_or_update with a password' do
    call(api.users.create_or_update('lab-users-u1', json: { password: password('lab-users-u1'), tags: 'management' }), expect: 201)
  end

  example 'users.create_or_update with password_hash' do
    call(api.users.create_or_update('lab-users-u2', json: { password_hash: state[:hash], hashing_algorithm: 'rabbit_password_hashing_sha256', tags: ['monitoring'] }), expect: 201)
  end

  example 'users.create_or_update without a password' do
    call(api.users.create_or_update('lab-users-u3', json: { tags: '' }), expect: 201)
  end

  example 'users.create_or_update again' do
    call(api.users.create_or_update('lab-users-u1', json: { password: password('lab-users-u1'), tags: 'management,policymaker' }), expect: 204)
  end

  example 'users.show' do
    r = call(api.users.show('lab-users-u2'))
    check('users.show: tags and algorithm', data(r)) { data(r)['tags'] == ['monitoring'] && data(r)['hashing_algorithm'] == 'rabbit_password_hashing_sha256' }
  end

  example 'users with pagination' do
    r = prepare(api.with(basic_auth: { user: 'lab-users-u2', pass: password('lab-users-u2') }).whoami)
    check('whoami: the user of the chain', data(r)) { data(r)['name'] == 'lab-users-u2' }
    prepare(api.with(basic_auth: { user: 'lab-users-u1', pass: 'not-the-password' }).overview, expect: 401)
    r = call(api.users(params: { page: 1, page_size: 2, name: '^lab-users-u', use_regex: true }))
    check('users: a page', data(r)) { page?(data(r)) }
  end

  example 'users with columns and sort' do
    r = call(api.users(params: { columns: 'name,tags', sort: 'name', sort_reverse: true }))
    check('users: name and tags only, reverse order', data(r)) { l = names(data(r)); data(r).all? { |u| u.keys.sort == %w[name tags] } && l == l.sort.reverse }
  end

  example 'permissions.set' do
    call(api.permissions.set(v, 'lab-users-u1', json: { configure: '.*', write: '.*', read: '.*' }), expect: 201)
  end

  example 'permissions.set again' do
    call(api.permissions.set(v, 'lab-users-u1', json: { configure: '^ar', write: '.*', read: '.*' }), expect: 204)
  end

  example 'permissions.show' do
    r = call(api.permissions.show(v, 'lab-users-u1'))
    check('permissions.show: what was set', data(r)) { data(r)['configure'] == '^ar' }
  end

  example 'permissions' do
    r = call(api.permissions)
    check('permissions: the list holds it', data(r)) { data(r).any? { |p| p['user'] == 'lab-users-u1' && p['vhost'] == v } }
  end

  example 'users.permissions' do
    r = call(api.users.permissions('lab-users-u1'))
    check('users.permissions: one vhost', data(r)) { data(r).map { |p| p['vhost'] } == [v] }
  end

  example 'vhosts.permissions' do
    r = call(api.vhosts.permissions(v))
    check('vhosts.permissions: the users of the vhost', data(r)) { data(r).map { |p| p['user'] }.include?('lab-users-u1') }
  end

  example 'users.without_permissions' do
    r = call(api.users.without_permissions)
    check('users.without_permissions: lab-users-u2 and lab-users-u3, not lab-users-u1', data(r)) { l = names(data(r)); l.include?('lab-users-u3') && l.include?('lab-users-u2') && !l.include?('lab-users-u1') }
  end

  example 'permissions.clear' do
    call(api.permissions.clear(v, 'lab-users-u1'), expect: 204)
  end

  example 'permissions.show after clear' do
    call(api.permissions.show(v, 'lab-users-u1'), expect: 404)
    quietly { api.permissions.set(v, 'lab-users-u1', json: { configure: '.*', write: '.*', read: '.*' }).run }
  end

  example 'user_limits.set' do
    call(api.user_limits.set('lab-users-u1', 'max-connections', json: { value: 10 }), expect: 204)
  end

  example 'user_limits.of_user' do
    r = call(api.user_limits.of_user('lab-users-u1'))
    check('user_limits.of_user: the limit', data(r)) { data(r).first.dig('value', 'max-connections') == 10 }
  end

  example 'user_limits' do
    r = call(api.user_limits)
    check('user_limits: the list holds it', data(r)) { data(r).any? { |l| l['user'] == 'lab-users-u1' } }
  end

  example 'user_limits.clear' do
    call(api.user_limits.clear('lab-users-u1', 'max-connections'), expect: 204)
    check('user_limits.of_user after clear: none') { api.user_limits.of_user('lab-users-u1').run.data.empty? }
  end

  example 'topic_permissions.set' do
    call(api.topic_permissions.set(v, 'lab-users-u1', json: { exchange: 'amq.topic', write: '^ar', read: '.*' }), expect: 201)
  end

  example 'topic_permissions.set for another exchange' do
    call(api.topic_permissions.set(v, 'lab-users-u1', json: { exchange: 'amq.direct', write: '.*', read: '.*' }), expect: 204)
  end

  example 'topic_permissions.show' do
    r = call(api.topic_permissions.show(v, 'lab-users-u1'))
    check('topic_permissions.show: both exchanges', data(r)) { data(r).map { |p| p['exchange'] }.sort == %w[amq.direct amq.topic] }
  end

  example 'topic_permissions' do
    r = call(api.topic_permissions)
    check('topic_permissions: the list holds them', data(r)) { data(r).count { |p| p['user'] == 'lab-users-u1' } == 2 }
  end

  example 'users.topic_permissions' do
    r = call(api.users.topic_permissions('lab-users-u1'))
    check('users.topic_permissions: both', data(r)) { data(r).size == 2 }
  end

  example 'vhosts.topic_permissions' do
    r = call(api.vhosts.topic_permissions(v))
    check('vhosts.topic_permissions: both', data(r)) { data(r).size == 2 }
  end

  example 'topic_permissions.clear_for_exchange' do
    call(api.topic_permissions.clear_for_exchange(v, 'lab-users-u1', 'amq.topic'), expect: 204)
    check('topic_permissions after clear_for_exchange: one left') { api.topic_permissions.show(v, 'lab-users-u1').run.data.map { |p| p['exchange'] } == ['amq.direct'] }
  end

  example 'topic_permissions.clear' do
    call(api.topic_permissions.clear(v, 'lab-users-u1'), expect: 204)
  end

  example 'topic_permissions.show after clear' do
    call(api.topic_permissions.show(v, 'lab-users-u1'), expect: 404)
  end

  example 'users.bulk_delete' do
    call(api.users.bulk_delete(json: { users: ['lab-users-u3'] }), expect: 204)
  end

  example 'users.show of a deleted user' do
    call(api.users.show('lab-users-u3'), expect: 404)
  end

  example 'users.delete' do
    %w[lab-users-u1 lab-users-u2].each { |u| call(api.users.delete(u), expect: 204) }
  end
end
