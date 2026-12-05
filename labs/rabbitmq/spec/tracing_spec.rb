# frozen_string_literal: true

require_relative 'spec_helper'

# Traces and their files: 16 calls of the recipe.
RSpec.describe 'rabbitmq: traces and their files', :aggregate_failures do
  def v = 'lab-tracing-v1'

  before(:context) do
    api.vhosts.create_or_update(v).run
    api.exchanges.declare(v, 'lab-tracing.in', json: { type: 'topic', durable: true, auto_delete: false, internal: false, arguments: {} }).run
  end

  after(:context) do
    quietly { api.traces.stop(v, 'lab-tracing-trace').run }
    quietly { api.traces.stop_on_node(n2, v, 'lab-tracing-trace2').run }
    [n1, n2, n3].each do |node|
      %w[lab-tracing-trace.log lab-tracing-trace2.log].each { |file| quietly { api.trace_files.delete_on_node(node, file).run } }
    end
    remove_vhost(v)
  end

  example 'traces.start' do
    call(api.traces.start(v, 'lab-tracing-trace', json: { format: 'json', pattern: '#', max_payload_bytes: 100 }.merge(tracer)), expect: 201)
  end

  example 'traces.show' do
    r = call(api.traces.show(v, 'lab-tracing-trace'))
    check('traces.show: json, #', trace_data(r)) { trace_data(r)['format'] == 'json' && trace_data(r)['pattern'] == '#' }
    check('traces.show: response.data refuses the repeated keys, as the header of the recipe says') do
      r.data
      false
    rescue (defined?(ApiRecipes::UnreadableResponse) ? ApiRecipes::UnreadableResponse : HTTP::ParseError)
      true
    end
    check("traces.show: the password of the tracer never comes back") { !r.body.to_s.include?(admin_pass) && trace_data(r)["tracer_connection_username"] == admin }
  end

  example 'traces' do
    r = call(api.traces)
    check('traces: the list holds it', trace_data(r)) { names(trace_data(r)).include?('lab-tracing-trace') }
  end

  example 'traces.in_vhost' do
    r = call(api.traces.in_vhost(v))
    check('traces.in_vhost: one', trace_data(r)) { names(trace_data(r)) == ['lab-tracing-trace'] }
  end

  example 'traces.on_node' do
    r = call(api.traces.on_node(n1))
    check('traces.on_node: one', trace_data(r)) { names(trace_data(r)) == ['lab-tracing-trace'] }
  end

  example 'traces.in_vhost_on_node' do
    r = call(api.traces.in_vhost_on_node(n1, v))
    check('traces.in_vhost_on_node: one', trace_data(r)) { names(trace_data(r)) == ['lab-tracing-trace'] }
  end

  example 'traces.show_on_node' do
    r = call(api.traces.show_on_node(n1, v, 'lab-tracing-trace'))
    check('traces.show_on_node: the trace', trace_data(r)) { trace_data(r)['name'] == 'lab-tracing-trace' }
    quietly { api.exchanges.publish(v, 'lab-tracing.in', json: { properties: {}, routing_key: 'lab-tracing.traced', payload: 'traced', payload_encoding: 'string' }).run }
    check('trace_files: the file grew') { eventually { api.trace_files.run.data.find { |f| f['name'] == 'lab-tracing-trace.log' }&.fetch('size').to_i.positive? } }
  end

  example 'trace_files' do
    r = call(api.trace_files)
    check('trace_files: the file of the trace', trace_data(r)) { names(trace_data(r)).include?('lab-tracing-trace.log') }
  end

  example 'trace_files.on_node' do
    r = call(api.trace_files.on_node(n1))
    check('trace_files.on_node: the same file', trace_data(r)) { names(trace_data(r)).include?('lab-tracing-trace.log') }
  end

  example 'trace_files.show' do
    r = call(api.trace_files.show('lab-tracing-trace.log'))
    check('trace_files.show: text with the traced message') { r.mime_type == 'text/plain' && r.body.to_s.include?('lab-tracing.traced') }
  end

  example 'trace_files.show_on_node' do
    r = call(api.trace_files.show_on_node(n1, 'lab-tracing-trace.log'))
    check('trace_files.show_on_node: the same text') { r.body.to_s.include?('lab-tracing.traced') }
  end

  example 'traces.stop' do
    call(api.traces.stop(v, 'lab-tracing-trace'), expect: 204)
  end

  example 'traces.start_on_node' do
    call(api.traces.start_on_node(n2, v, 'lab-tracing-trace2', json: { format: 'text', pattern: 'lab-tracing.#' }.merge(tracer)), expect: 201)
  end

  example 'traces.show_on_node of the other node' do
    r = call(api.traces.show_on_node(n2, v, 'lab-tracing-trace2'))
    check('traces.show_on_node: format text', trace_data(r)) { trace_data(r)['format'] == 'text' }
  end

  example 'traces.stop_on_node' do
    call(api.traces.stop_on_node(n2, v, 'lab-tracing-trace2'), expect: 204)
    check('trace_files.on_node: the file of the other node') { api.trace_files.on_node(n2).run.data.any? { |f| f['name'] == 'lab-tracing-trace2.log' } }
  end

  example 'trace_files.delete_on_node' do
    call(api.trace_files.delete_on_node(n2, 'lab-tracing-trace2.log'), expect: 204)
  end

  example 'trace_files.delete' do
    call(api.trace_files.delete('lab-tracing-trace.log'), expect: 204)
    check('trace_files: none left') { api.trace_files.run.data.none? { |f| f['name'].start_with?('lab-tracing-') } }
  end
end
