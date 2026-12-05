# frozen_string_literal: true

module Lab
  # Which calls of the recipe the suite made.
  class Calls
    # The name of every call of a recipe, written as
    # Endpoint#definition.full_name writes it: 'rabbitmq.queues.declare'.
    def self.of(definition)
      definition.routes.map { |route| route.call.gsub(/\([^)]*\)/, '') }
    end

    def initialize
      @counts = Hash.new(0)
    end

    def record(name)
      @counts[name.to_s] += 1
    end

    def names = @counts.keys

    def total = @counts.values.sum

    def made(definition) = self.class.of(definition) & names

    def missed(definition) = self.class.of(definition) - names
  end
end
