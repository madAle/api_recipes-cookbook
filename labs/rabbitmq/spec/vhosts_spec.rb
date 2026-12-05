# frozen_string_literal: true

require_relative 'spec_helper'

# Virtual hosts: 7 calls of the recipe.
RSpec.describe 'rabbitmq: virtual hosts', :aggregate_failures do
  def v = 'lab-vhosts-v1'
  def v_odd = 'lab-vhosts v/2'

  after(:context) do
    remove_vhost(v_odd)
    remove_vhost(v)
  end

  example 'vhosts.create_or_update creates' do
    call(api.vhosts.create_or_update(v, json: { description: 'api_recipes test', tags: 'ar,test', default_queue_type: 'classic' }), expect: 201)
  end

  example 'vhosts.create_or_update again' do
    call(api.vhosts.create_or_update(v, json: { description: 'api_recipes test', tags: 'ar,test' }), expect: 204)
  end

  example 'vhosts.create_or_update without a body' do
    call(api.vhosts.create_or_update(v_odd), expect: 201)
  end

  example 'vhosts.show' do
    r = call(api.vhosts.show(v))
    check('vhosts.show: description and tags', data(r)) { data(r)['description'] == 'api_recipes test' && data(r)['tags'] == %w[ar test] }
  end

  example 'vhosts.show of a name with a space and a slash' do
    r = call(api.vhosts.show(v_odd))
    check('vhosts.show: the name comes back as it was given', data(r)) { data(r)['name'] == v_odd }
  end

  example 'vhosts.show of /' do
    r = call(api.vhosts.show('/'))
    check('vhosts.show: the default vhost /', data(r)) { data(r)['name'] == '/' }
  end

  example 'vhosts with pagination: RabbitMQ 4.4.1 answers 500' do
    call(api.vhosts(params: { page: 1, page_size: 10 }), expect: 500)
  end

  example 'vhosts with sort, sort_reverse and columns' do
    r = call(api.vhosts(params: { sort: 'name', sort_reverse: true, columns: 'name' }))
    check('vhosts: reverse order; columns is ignored', data(r)) { l = names(data(r)); l == l.sort.reverse && data(r).first.keys.size > 1 }
  end

  example 'vhosts.protect_from_deletion' do
    call(api.vhosts.protect_from_deletion(v_odd))
    check('vhosts.show: protected_from_deletion') { api.vhosts.show(v_odd).run.data.dig('metadata', 'protected_from_deletion') == true || api.vhosts.show(v_odd).run.data['protected_from_deletion'] == true }
  end

  example 'vhosts.delete of a protected vhost is refused' do
    call(api.vhosts.delete(v_odd), expect: 400..499)
  end

  example 'vhosts.unprotect_from_deletion' do
    call(api.vhosts.unprotect_from_deletion(v_odd))
  end

  example 'vhosts.delete' do
    call(api.vhosts.delete(v_odd), expect: 204)
  end

  example 'vhosts.show of a deleted vhost' do
    call(api.vhosts.show(v_odd), expect: 404)
  end

  example 'vhosts.start_on' do
    call(api.vhosts.start_on(v, n2), expect: 204)
  end

  example 'vhosts.start_on an unknown node' do
    call(api.vhosts.start_on(v, 'rabbit@nowhere'), expect: 400)
  end
end
