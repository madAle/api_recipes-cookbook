# frozen_string_literal: true

module Lab
  # The passwords and tokens a lab uses. The kit looks for them in the log of
  # the gem, and takes them out of the messages it writes.
  class Secrets
    PLACEHOLDER = '[FILTERED]'
    MINIMUM = 8

    def initialize(values = [])
      @values = []
      values.each { |value| add(value) }
    end

    # Declares a secret and returns it, so that a spec can write
    # `password = secret('...')`. A short text is refused: taking it out of a
    # message would take out half of the message.
    def add(value)
      unless value.is_a?(String) && value.size >= MINIMUM
        raise ArgumentError, "a secret of a lab is a text of at least #{MINIMUM} characters"
      end

      @values << value.dup.freeze unless @values.include?(value)
      value
    end

    def size = @values.size

    # text with every declared secret replaced, the longest first.
    def redact(text)
      result = text.to_s.dup.force_encoding(Encoding::UTF_8).scrub('?')
      @values.sort_by { |value| -value.size }.each { |value| result = result.gsub(value) { PLACEHOLDER } }
      result
    end

    # Which declared secrets text holds: their positions, from 1, in the order
    # they were declared. Never the values.
    def found_in(text)
      text = text.to_s
      @values.each_index.select { |index| text.include?(@values[index]) }.map { |index| index + 1 }
    end
  end
end
