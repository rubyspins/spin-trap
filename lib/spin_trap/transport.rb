# frozen_string_literal: true
# strict: true

require_relative "errors"
require_relative "request"
require_relative "response"

module SpinTrap
  # Injectable HTTP transport adapter backed directly by a SpinTrap::Registry.
  class Transport
    def initialize(registry = SpinTrap.registry) = @registry = registry

    def call(method:, uri:, headers: nil, body: nil, &block)
      request = Request.new(method:, uri:, headers:, body:)
      stub = @registry.match_stub(request)
      raise NetConnectNotAllowedError, @registry.format_unmatched_error(request) if stub.nil?

      @registry.record(request)
      ResponseBuilder.execute(stub.next_action, request, response_body_permitted: request.method != :head, &block)
    end
  end
end
