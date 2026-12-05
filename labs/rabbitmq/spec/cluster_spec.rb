# frozen_string_literal: true

require_relative 'spec_helper'

# The cluster and its nodes: 16 calls of the recipe.
RSpec.describe 'rabbitmq: the cluster and its nodes', :aggregate_failures do
  state = {}

  after(:context) do
    quietly { api.cluster_name.set(json: { name: state[:original_name] }).run } if state[:original_name]
  end

  example 'overview' do
    r = call(api.overview)
    check('overview: the version of the broker and a cluster name') { (!lab.fixed_image? || data(r)['rabbitmq_version'] == '4.4.1') && data(r)['cluster_name'] }
  end

  example 'overview with columns' do
    r = call(api.overview(params: { columns: 'rabbitmq_version,node' }))
    check('overview: columns keeps only those keys') { data(r).keys.sort == %w[node rabbitmq_version] }
  end

  # The other examples reach the API at the default of api_path, api. Another
  # path goes in the address, and this broker serves nothing there.
  example 'overview under another api_path' do
    endpoint = api.with(variables: { api_path: 'lab-nowhere/api' }).overview
    check('api_path: the path given goes in the address') { URI(endpoint.url).path == '/lab-nowhere/api/overview' }
    prepare(endpoint, expect: 404)
  end

  example 'version' do
    r = call(api.version)
    check('version: a JSON string') { data(r).is_a?(String) && (!lab.fixed_image? || data(r) == '4.4.1') }
  end

  example 'whoami' do
    r = call(api.whoami)
    check('whoami: the user of the credential') { data(r)['name'] == admin }
  end

  example 'cluster_name' do
    state[:original_name] = data(call(api.cluster_name))&.fetch('name')
  end

  example 'cluster_name.set' do
    call(api.cluster_name.set(json: { name: 'lab-cluster-cluster' }))
    check('cluster_name.set: the name changed') { api.cluster_name.run.data['name'] == 'lab-cluster-cluster' }
    quietly { api.cluster_name.set(json: { name: state[:original_name] }).run }
  end

  example 'extensions' do
    r = call(api.extensions)
    check('extensions: the plugins with a page of their own') { JSON.generate(data(r)).include?('shovel.js') }
  end

  example 'ui_init' do
    r = call(api.ui_init)
    check('ui_init: settings, vhosts and nodes') { %w[settings vhosts nodes].all? { |k| data(r).key?(k) } }
  end

  example 'effective_config' do
    r = call(api.effective_config)
    check('effective_config: text, not JSON') { r.mime_type == 'text/plain' && r.body.to_s.include?('{rabbit,') }
  end

  example 'nodes' do
    r = call(api.nodes)
    check('nodes: three nodes') { names(data(r)).sort == [n1, n2, n3] }
  end

  example 'nodes.show' do
    r = call(api.nodes.show(n1))
    check('nodes.show: no memory without the parameter') { data(r)['name'] == n1 && !data(r).key?('memory') }
  end

  example 'nodes.show with memory and binary' do
    r = call(api.nodes.show(n1, params: { memory: true, binary: true }))
    check('nodes.show: memory=true and binary=true add them') { data(r)['memory'].is_a?(Hash) && data(r)['binary'].is_a?(Hash) }
  end

  example 'nodes.show with node_stats_age' do
    # A node that has just started has no samples yet: the broker collects
    # its statistics every few seconds.
    eventually { api.nodes.show(n1, params: { node_stats_age: 60, node_stats_incr: 5 }).run.data.dig('mem_used_details', 'samples').is_a?(Array) }
    r = call(api.nodes.show(n1, params: { node_stats_age: 60, node_stats_incr: 5 }))
    check('nodes.show: node_stats_age gives samples') { data(r).dig('mem_used_details', 'samples').is_a?(Array) }
  end

  example 'nodes.memory' do
    r = call(api.nodes.memory(n2))
    check('nodes.memory: bytes by category') { data(r).dig('memory', 'total').is_a?(Hash) }
  end

  example 'nodes.memory_relative' do
    r = call(api.nodes.memory_relative(n2))
    check('nodes.memory_relative: percentages, total 100') { data(r).dig('memory', 'total') == 100 }
  end

  example 'nodes.ets_memory' do
    r = call(api.nodes.ets_memory(n3))
    check('nodes.ets_memory: bytes by table') { data(r).dig('ets_tables_memory', 'total').to_i > 100 }
  end

  example 'nodes.ets_memory_relative' do
    r = call(api.nodes.ets_memory_relative(n3))
    check('nodes.ets_memory_relative: total is 100') { data(r).dig('ets_tables_memory', 'total') == 100 }
  end

  example 'nodes.ets_memory_filtered' do
    r = call(api.nodes.ets_memory_filtered(n3, 'management'))
    check('nodes.ets_memory_filtered: the tables of the management plugin') { data(r)['ets_tables_memory'].keys.any? { |k| k.include?('stats') } }
  end

  example 'nodes.ets_memory_filtered_relative' do
    r = call(api.nodes.ets_memory_filtered_relative(n3, 'management'))
    check('nodes.ets_memory_filtered_relative: total is 100') { data(r).dig('ets_tables_memory', 'total') == 100 }
  end
end
