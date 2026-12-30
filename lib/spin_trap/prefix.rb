# frozen_string_literal: true
# strict: true

module SpinTrap
  # Explicit URI prefix pattern for stub_request and requested?.
  class Prefix
    attr_reader :value

    def initialize(value)
      raise ArgumentError, "prefix must be a non-empty String" unless value.is_a?(String) && !value.empty?

      @value = value
    end

    def match?(uri_string) = uri_string.start_with?(@value)
    def to_s = "#{@value}*"
  end
end
