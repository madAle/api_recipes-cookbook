# frozen_string_literal: true

module Lab
  # What every example of a lab can use.
  module Helpers
    def lab = Lab.session

    def api = lab.api

    # Declares a password that the suite makes, and returns it.
    def secret(value) = lab.secrets.add(value)

    # Makes one call of the recipe and notes that it was made, and whether its
    # request left a line in the log of the gem. Returns the response, also
    # when the gem raised for its code. The example fails when the code is not
    # one of expect, and when the gem refused a 2xx: a user of the recipe would
    # get an error for a call that worked.
    def call(endpoint, expect: 200..299)
      definition = endpoint.definition
      lab.calls.record(definition.full_name)
      refused = false
      response = lab.watch_request do
        endpoint.run
      rescue ApiRecipes::ResponseCodeNotAsExpected => e
        refused = true
        e.response
      end
      problem = Helpers.problem(response.code, expect, refused)
      if problem
        RSpec::Expectations.fail_with("#{definition.verb.to_s.upcase} #{response.uri.path} answered #{response.code}: " \
                                      "#{problem}. Body: #{lab.excerpt(response.body.to_s)}")
      end
      response
    end

    # nil when the code is fine, else what is wrong with it.
    def self.problem(code, expect, refused)
      accepted = Array(expect).flatten.any? { |one| one === code } # rubocop:disable Style/CaseEquality
      return "expected #{expect.inspect}" unless accepted
      return 'the recipe refuses this code (ok_code), so a user of the recipe gets ResponseCodeNotAsExpected' if refused && (200..299).cover?(code)

      nil
    end

    # The data of a response, nil when it has no body. Works the same with
    # every version of the gem.
    def data(response)
      return nil if response.nil?

      response.body.to_s.strip.empty? ? nil : response.data
    end

    # Calls the block until it gives a value, for at most seconds. Gives nil
    # when the time is over. An error in the block counts as no value yet.
    # Requests made in the block with `run` are not noted as calls.
    def eventually(seconds = 40, interval: 1)
      deadline = Process.clock_gettime(Process::CLOCK_MONOTONIC) + seconds
      loop do
        value = begin
          yield
        rescue StandardError
          nil
        end
        return value if value
        return nil if Process.clock_gettime(Process::CLOCK_MONOTONIC) > deadline

        sleep interval
      end
    end

    # The lines of Ruby of the Usage comment at the top of the recipe.
    def usage_lines
      File.readlines(lab.recipe_file, chomp: true).take_while { |line| line.start_with?('#') }
          .select { |line| line.start_with?('#   ') }.map { |line| line.delete_prefix('#   ') }
    end
  end
end
