# frozen_string_literal: true

require_relative 'spec_helper'

# The lines of Ruby of the Usage comment at the top of the recipe, run against
# the broker. They are requests of a reader of the recipe, made with `run`:
# they are not noted as calls of the suite.
RSpec.describe 'rabbitmq: the Usage lines of the recipe', :aggregate_failures do
  before(:context) { quietly { api.queues.delete('/', 'orders').run } }

  after(:context) { quietly { api.queues.delete('/', 'orders').run } }

  example 'every line runs, and does what the comment shows' do
    lines = usage_lines
    expect(lines.size).to eq(8)
    scope = binding
    values = lines.map do |line|
      scope.eval(line)
    rescue StandardError => e
      RSpec::Expectations.fail_with("a line of Usage fails: #{line[0, 100]} (#{e.class})")
    end
    check('usage: the message published is read back') { Array(values[-2]).first&.fetch('payload') == 'hello' }
    check('usage: alarms answers 200') { values[-1] == 200 }
  end
end
