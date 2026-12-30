# frozen_string_literal: true
# strict: true

require "net/http"
require "stringio"
require_relative "stub"

module SpinTrap
  # Builds Net::HTTPResponse instances identically on CRuby and Spinel.
  module ResponseBuilder
    REASONS = {
      "200" => "OK",
      "201" => "Created",
      "202" => "Accepted",
      "204" => "No Content",
      "301" => "Moved Permanently",
      "302" => "Found",
      "304" => "Not Modified",
      "400" => "Bad Request",
      "401" => "Unauthorized",
      "403" => "Forbidden",
      "404" => "Not Found",
      "409" => "Conflict",
      "422" => "Unprocessable Content",
      "429" => "Too Many Requests",
      "500" => "Internal Server Error",
      "502" => "Bad Gateway",
      "503" => "Service Unavailable",
      "504" => "Gateway Timeout"
    }.freeze

    def self.execute(action, request, response_body_permitted: true, &block)
      raise_for(action) if action.raise_action?

      spec = resolve_spec(action, request)
      code_str = spec[:status].to_i.to_s # strict: allow status is Integer or numeric String
      reason_str = (spec[:reason] || REASONS[code_str] || "OK").to_s # strict: allow reason is String or nil
      bodyless = !response_body_permitted || bodyless_status?(code_str)
      body_str = bodyless ? nil : spec[:body].to_s # strict: allow body is String or nil
      build_http_response(code_str, reason_str, spec[:headers], body_str, response_body_permitted, &block)
    end

    def self.raise_for(action)
      err = action.error
      msg = action.error_message
      if err.is_a?(Exception) # strict: allow user exception instance
        raise err
      elsif err.is_a?(Class) # strict: allow user exception class
        msg.nil? ? raise(err) : raise(err, msg) # strict: allow user exception class
      else
        raise StandardError, err.to_s # strict: allow error message string
      end
    end
    private_class_method :raise_for

    def self.resolve_spec(action, request)
      handler = action.handler
      base = { status: action.status, headers: action.headers, body: action.body, reason: action.reason }
      return base if handler.nil? # strict: allow handler may be Proc or nil

      result = handler.call(request) # strict: allow dynamic response block
      return base.merge(body: result) unless result.is_a?(Hash) # strict: allow dynamic block returns Hash or body String

      {
        status: result.fetch(:status, result.fetch("status", action.status)),
        headers: result.fetch(:headers, result.fetch("headers", action.headers)),
        body: result.fetch(:body, result.fetch("body", "")),
        reason: result.fetch(:reason, result.fetch("reason", action.reason))
      }
    end
    private_class_method :resolve_spec

    def self.bodyless_status?(code_str) = code_str.start_with?("1") || code_str == "204" || code_str == "304"
    private_class_method :bodyless_status?

    def self.build_http_response(code_str, reason_str, headers, body_str, response_body_permitted, &)
      if RUBY_ENGINE == "spinel"
        build_spinel_response(code_str, reason_str, headers, body_str, &)
      else
        build_cruby_response(code_str, reason_str, headers, body_str, response_body_permitted, &)
      end
    end
    private_class_method :build_http_response

    def self.build_spinel_response(code_str, reason_str, headers, body_str, &)
      klass = Net::HTTPResponse.response_class(code_str)
      res = klass.new("1.1", code_str, reason_str, {}, body_str) # strict: allow Spinel HTTPResponse takes 5 args
      apply_headers(res, headers)
      yield res if block_given?
      res.body unless body_str.nil? || block_given?
      res
    end
    private_class_method :build_spinel_response

    def self.build_cruby_response(code_str, reason_str, headers, body_str, response_body_permitted, &)
      raw = format_raw_response(code_str, reason_str, headers, body_str)
      io = Net::BufferedIO.new(StringIO.new(raw))
      res = Net::HTTPResponse.read_new(io)
      res.reading_body(io, response_body_permitted) { yield res if block_given? }
      res
    end
    private_class_method :build_cruby_response

    def self.apply_headers(res, headers)
      return nil if headers.nil? # strict: allow headers may be Hash or nil

      headers.each do |key, value|
        next if value.nil? # strict: allow header value may be nil

        if value.is_a?(Array) # strict: allow header value may be String or Array
          value.each { |item| res.add_field(key.to_s, item.to_s) } # strict: allow header array items
        else
          res.add_field(key.to_s, value.to_s) # strict: allow header key/value
        end
      end
      nil
    end
    private_class_method :apply_headers

    def self.format_raw_response(code_str, reason_str, headers, body_str)
      lines = "HTTP/1.1 #{code_str} #{reason_str}\r\n"
      has_length = append_raw_headers(lines, headers)
      lines << "Content-Length: #{body_str.bytesize}\r\n" if !body_str.nil? && !has_length
      lines << "\r\n"
      lines << body_str unless body_str.nil?
      lines
    end
    private_class_method :format_raw_response

    def self.append_raw_headers(lines, headers)
      has_length = false
      return has_length if headers.nil?

      headers.each do |key, value|
        next if value.nil?

        name = key.to_s # strict: allow header keys are String or Symbol
        lower = name.downcase
        has_length = true if lower == "content-length" || lower == "transfer-encoding"
        append_header_line(lines, name, value)
      end
      has_length
    end
    private_class_method :append_raw_headers

    def self.append_header_line(lines, name, value)
      if value.is_a?(Array)
        value.each { |item| lines << "#{name}: #{item}\r\n" } # strict: allow header array values
      else
        lines << "#{name}: #{value}\r\n"
      end
      nil
    end
    private_class_method :append_header_line
  end
end
