# frozen_string_literal: true
# strict: true

require_relative "matcher"

module SpinTrap
  # Static or dynamic response action queued on a Stub.
  class ResponseAction
    attr_reader :status, :headers, :body, :reason, :handler

    def initialize(status: 200, headers: nil, body: "", reason: nil, handler: nil)
      @status = status
      @headers = headers
      @body = body
      @reason = reason
      @handler = handler
    end

    def raise_action? = false
  end

  # Simulated network error action queued on a Stub.
  class RaiseAction
    attr_reader :error, :error_message

    def initialize(error, message = nil)
      @error = error
      @error_message = message
    end

    def raise_action? = true
  end

  # Fluent HTTP stub pairing a Matcher with one or more sequential actions.
  class Stub
    attr_reader :matcher, :times_invoked

    def initialize(matcher)
      @lock = Mutex.new
      @matcher = matcher
      @actions = []
      @times_invoked = 0
    end

    def with(headers: nil, query: nil, body: nil, &block)
      @matcher.with(headers:, query:, body:, &block)
      self
    end

    def to_return(status: 200, headers: nil, body: "", reason: nil, &block)
      @actions << ResponseAction.new(status:, headers:, body:, reason:, handler: block)
      self
    end

    def to_raise(error = StandardError, message = nil)
      @actions << RaiseAction.new(error, message)
      self
    end

    def then = self

    def matches?(request) = @matcher.matches?(request)
    def mismatch_reasons(request) = @matcher.mismatch_reasons(request)
    def mismatch_score(request) = @matcher.mismatch_score(request)
    def describe = @matcher.describe

    # Returns the next action in sequence, repeating the last one once exhausted.
    def next_action
      index = @lock.synchronize { (@times_invoked += 1) - 1 }
      return ResponseAction.new if @actions.empty?

      clamped = index < @actions.length ? index : @actions.length - 1
      @actions[clamped] || ResponseAction.new
    end
  end
end
