# frozen_string_literal: true
# strict: true

require "json"
require "uri"
require_relative "prefix"
require_relative "request"

module SpinTrap
  # Matches a SpinTrap::Request against method, URI, query, headers, body, and optional block.
  class Matcher
    METHODS = %i[any get post put patch delete head options trace].freeze

    attr_reader :method, :uri_pattern, :headers, :query, :body

    def initialize(method, uri_pattern)
      @method = normalize_method(method)
      @uri_pattern = normalize_uri_pattern(uri_pattern)
      @headers = nil
      @query = nil
      @body = nil
      @predicate = nil
    end

    def with(headers: nil, query: nil, body: nil, &block)
      @headers = normalize_expected_headers(headers) unless headers.nil?
      @query = normalize_expected_query(query) unless query.nil?
      @body = body unless body.nil?
      @predicate = block if block_given?
      self
    end

    def matches?(request) = mismatch_reasons(request).empty?

    def mismatch_score(request)
      score = 0
      score += 5 unless method_matches?(request)
      score += 10 unless uri_matches?(request)
      score + mismatch_reasons(request).length
    end

    def mismatch_reasons(request)
      reasons = []
      reasons << "method: expected #{@method.to_s.upcase}, got #{request.method.to_s.upcase}" unless method_matches?(request)
      append_uri_mismatches(request, reasons)
      append_header_mismatches(request, reasons)
      append_body_mismatches(request, reasons)
      reasons << "block predicate returned falsy" if @predicate && !@predicate.call(request) # strict: allow user predicate block
      reasons
    end

    def describe
      parts = ["#{@method.to_s.upcase} #{describe_uri}"]
      parts << "query=#{format_value(@query)}" if @query
      parts << "headers=#{format_value(@headers)}" if @headers
      parts << "body=#{format_value(@body)}" unless @body.nil?
      parts.join(" ")
    end

    private

    def normalize_method(value)
      sym = value.to_s.strip.downcase.to_sym # strict: allow accepts Symbol or String
      raise ArgumentError, "unsupported HTTP method: #{value.inspect}" unless METHODS.include?(sym)

      sym
    end

    def normalize_uri_pattern(value)
      return value if value.is_a?(Regexp) || value.is_a?(Prefix)

      Request.new(method: :get, uri: value)
    end

    def normalize_expected_headers(raw)
      raise ArgumentError, "headers must be a Hash" unless raw.is_a?(Hash)

      out = {}
      raw.each { |k, v| out[k.to_s.downcase] = v } # strict: allow header keys are String or Symbol
      out
    end

    def normalize_expected_query(raw)
      raise ArgumentError, "query must be a Hash" unless raw.is_a?(Hash)

      out = {}
      raw.each { |k, v| out[k.to_s] = v } # strict: allow query keys are String or Symbol
      out
    end

    def method_matches?(request) = @method == :any || @method == request.method

    def uri_matches?(request)
      pattern = @uri_pattern
      return pattern.match?(request.uri_string) if pattern.is_a?(Regexp) || pattern.is_a?(Prefix)

      request.base_uri == pattern.base_uri
    end

    def append_uri_mismatches(request, reasons)
      pattern = @uri_pattern
      if pattern.is_a?(Regexp) || pattern.is_a?(Prefix)
        reasons << "uri: #{request.uri_string.inspect} did not match #{describe_uri}" unless pattern.match?(request.uri_string)
        append_extra_query_mismatches(request, reasons) if @query
      else
        append_exact_uri_mismatches(request, pattern, reasons)
      end
      nil
    end

    def append_exact_uri_mismatches(request, expected_req, reasons)
      if request.base_uri != expected_req.base_uri
        reasons << "uri: expected #{expected_req.base_uri}, got #{request.base_uri}"
        return nil
      end
      expected_query = combined_query(expected_req)
      reasons << "query: expected #{expected_query.inspect}, got #{request.query_pairs.inspect}" unless query_matches_exact?(
        request.query_pairs, expected_query
      )
      nil
    end

    def combined_query(expected_req)
      pairs = expected_req.query_pairs.dup
      @query&.each { |k, v| pairs << [k, v] }
      pairs
    end

    def query_matches_exact?(actual_pairs, expected_pairs)
      return false unless actual_pairs.length == expected_pairs.length

      remaining = actual_pairs.dup
      expected_pairs.all? do |exp_key, exp_val|
        idx = remaining.index do |act_key, act_val|
          act_key.to_s == exp_key.to_s && value_matches?(exp_val, act_val.to_s) # strict: allow pair values are untyped
        end
        next false if idx.nil?

        remaining.delete_at(idx)
        true
      end
    end

    def append_extra_query_mismatches(request, reasons)
      actual = request.query_pairs
      @query&.each do |key, expected|
        matched = actual.any? do |act_key, act_val|
          act_key.to_s == key && value_matches?(expected, act_val.to_s) # strict: allow pair values are untyped
        end
        reasons << "query: missing or mismatched #{key.inspect}" unless matched
      end
      nil
    end

    def append_header_mismatches(request, reasons)
      return nil if @headers.nil?

      @headers.each do |key, expected|
        actual = request.headers[key]
        reasons << "header #{key.inspect}: expected #{expected.inspect}, got #{actual.inspect}" if actual.nil? || !value_matches?(expected, actual)
      end
      nil
    end

    def append_body_mismatches(request, reasons)
      return nil if @body.nil?

      reasons << "body: did not match #{format_value(@body)}" unless body_matches?(request)
      nil
    end

    def body_matches?(request)
      expected = @body
      actual_body = request.body
      case expected
      when String then actual_body == expected
      when Regexp then expected.match?(actual_body)
      when Hash then request.form? ? form_matches?(expected, actual_body) : json_matches?(expected, actual_body)
      when Array then json_matches?(expected, actual_body)
      when Proc then expected.call(actual_body) ? true : false # strict: allow user body matcher Proc
      else actual_body == expected.to_s # strict: allow fallback body comparison
      end
    end

    def form_matches?(expected_hash, actual_body)
      pairs = expected_hash.map { |key, value| [key, value] }
      query_matches_exact?(URI.decode_www_form(actual_body), pairs)
    rescue ArgumentError
      false
    end

    def json_matches?(expected_json, actual_body)
      return false if actual_body.empty?

      parsed = JSON.parse(actual_body)
      stringify_keys(parsed) == stringify_keys(expected_json) # strict: allow JSON values are dynamically typed
    rescue JSON::ParserError
      false
    end

    def stringify_keys(value)
      if value.is_a?(Hash)
        out = {}
        value.each { |k, v| out[k.to_s] = stringify_keys(v) } # strict: allow JSON hash keys/values are dynamic
        out
      elsif value.is_a?(Array)
        value.map { |item| stringify_keys(item) }
      else
        value
      end
    end

    def value_matches?(expected, actual)
      return expected.match?(actual) if expected.is_a?(Regexp)

      actual == expected.to_s # strict: allow expected value may be String or Integer
    end

    def describe_uri
      pattern = @uri_pattern
      return pattern.inspect if pattern.is_a?(Regexp)
      return pattern.to_s if pattern.is_a?(Prefix)

      pattern.uri_string
    end

    def format_value(value)
      if value.is_a?(Hash)
        pairs = value.map { |k, v| "#{format_value(k)} => #{format_value(v)}" } # strict: allow polymorphic diagnostic formatting
        return "{#{pairs.join(", ")}}"
      end
      if value.is_a?(Array)
        items = value.map { |item| format_value(item) } # strict: allow polymorphic diagnostic formatting
        return "[#{items.join(", ")}]"
      end

      value.inspect # strict: allow formatting arbitrary expected value for diagnostics
    end
  end
end
