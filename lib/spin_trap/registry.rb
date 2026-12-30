# frozen_string_literal: true
# strict: true

require_relative "errors"
require_relative "matcher"
require_relative "request"
require_relative "stub"

module SpinTrap
  # Thread-safe store of stubs, recorded requests, and outbound network policy.
  class Registry
    LOCALHOSTS = %w[localhost 127.0.0.1 ::1 [::1]].freeze

    def initialize
      @lock = Mutex.new
      @enabled = false
      @allow_net_connect = false
      @allow_localhost = false
      @allowed_hosts = []
      @stubs = []
      @requests = []
    end

    def enable!
      @lock.synchronize { @enabled = true }
      true
    end

    def disable!
      @lock.synchronize { @enabled = false }
      false
    end

    def enabled? = @lock.synchronize { @enabled }

    def disable_net_connect!(allow_localhost: false, allow: nil)
      @lock.synchronize do
        @allow_net_connect = false
        @allow_localhost = allow_localhost ? true : false
        @allowed_hosts = normalize_allowed(allow)
      end
      nil
    end

    def allow_net_connect!
      @lock.synchronize do
        @allow_net_connect = true
        @allow_localhost = true
        @allowed_hosts = []
      end
      nil
    end

    def net_connect_allowed?(host) = @lock.synchronize { host_allowed_unlocked?(host) }

    def stub_request(method, uri)
      stub = Stub.new(Matcher.new(method, uri))
      @lock.synchronize { @stubs << stub }
      stub
    end

    def requests
      copy = []
      @lock.synchronize { @requests.each { |req| copy << req } }
      copy
    end

    def record(request)
      @lock.synchronize { @requests << request }
      request
    end

    def match_stub(request)
      # Outside the lock: a matcher block may itself use SpinTrap.
      registered = stubs
      index = registered.length - 1
      while index >= 0
        candidate = registered[index]
        return candidate if candidate&.matches?(request)

        index -= 1
      end
      nil
    end

    def requested?(method, uri, times: nil, headers: nil, query: nil, body: nil, &block)
      matcher = Matcher.new(method, uri).with(headers:, query:, body:, &block)
      count = requests.count { |req| matcher.matches?(req) }
      return count > 0 if times.nil?

      raise ArgumentError, "times must be a non-negative Integer" unless times.is_a?(Integer) && times >= 0

      count == times
    end

    def reset!
      @lock.synchronize do
        @stubs.clear
        @requests.clear
      end
      nil
    end

    def format_unmatched_error(request)
      lines = ["Real HTTP connections are disabled. Unregistered request: #{request.signature}"]
      append_nearest_stub(lines, request, stubs)
      lines.join("\n")
    end

    private

    def stubs
      copy = []
      @lock.synchronize { @stubs.each { |stub| copy << stub } }
      copy
    end

    def normalize_allowed(allow)
      return [] if allow.nil?

      allow.is_a?(Array) ? allow.dup : [allow] # strict: allow accepts single rule or Array of rules
    end

    def host_allowed_unlocked?(host)
      return true if @allow_net_connect

      normalized = host.to_s.downcase
      return true if @allow_localhost && LOCALHOSTS.include?(normalized)

      @allowed_hosts.any? { |rule| host_rule_matches?(rule, normalized) }
    end

    def host_rule_matches?(rule, host)
      return rule.match?(host) if rule.is_a?(Regexp)

      rule.to_s.downcase == host # strict: allow allowed host rule is String or Regexp
    end

    def append_nearest_stub(lines, request, stubs)
      if stubs.empty?
        lines << "No stubs are registered."
        return nil
      end

      nearest = nearest_stub(request, stubs)
      lines << "Nearest registered stub: #{nearest.describe}"
      nearest.mismatch_reasons(request).each { |reason| lines << "  - #{reason}" }
      nil
    end

    def nearest_stub(request, stubs)
      best = stubs[0]
      best_score = best.mismatch_score(request)
      stubs.each do |stub|
        score = stub.mismatch_score(request)
        if score < best_score
          best = stub
          best_score = score
        end
      end
      best
    end
  end
end
