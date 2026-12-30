# frozen_string_literal: true
# strict: true

require "net/http"
require "stringio"
require_relative "stub"

module SpinTrap
  # Builds Net::HTTPResponse instances identically on CRuby and Spinel.
  module ResponseBuilder
    REASONS = {
      "100" => "Continue",
      "101" => "Switching Protocols",
      "102" => "Processing",
      "103" => "Early Hints",
      "200" => "OK",
      "201" => "Created",
      "202" => "Accepted",
      "203" => "Non-Authoritative Information",
      "204" => "No Content",
      "205" => "Reset Content",
      "206" => "Partial Content",
      "207" => "Multi-Status",
      "208" => "Already Reported",
      "226" => "IM Used",
      "300" => "Multiple Choices",
      "301" => "Moved Permanently",
      "302" => "Found",
      "303" => "See Other",
      "304" => "Not Modified",
      "305" => "Use Proxy",
      "307" => "Temporary Redirect",
      "308" => "Permanent Redirect",
      "400" => "Bad Request",
      "401" => "Unauthorized",
      "402" => "Payment Required",
      "403" => "Forbidden",
      "404" => "Not Found",
      "405" => "Method Not Allowed",
      "406" => "Not Acceptable",
      "407" => "Proxy Authentication Required",
      "408" => "Request Timeout",
      "409" => "Conflict",
      "410" => "Gone",
      "411" => "Length Required",
      "412" => "Precondition Failed",
      "413" => "Content Too Large",
      "414" => "URI Too Long",
      "415" => "Unsupported Media Type",
      "416" => "Range Not Satisfiable",
      "417" => "Expectation Failed",
      "421" => "Misdirected Request",
      "422" => "Unprocessable Content",
      "423" => "Locked",
      "424" => "Failed Dependency",
      "425" => "Too Early",
      "426" => "Upgrade Required",
      "428" => "Precondition Required",
      "429" => "Too Many Requests",
      "431" => "Request Header Fields Too Large",
      "451" => "Unavailable For Legal Reasons",
      "500" => "Internal Server Error",
      "501" => "Not Implemented",
      "502" => "Bad Gateway",
      "503" => "Service Unavailable",
      "504" => "Gateway Timeout",
      "505" => "HTTP Version Not Supported",
      "506" => "Variant Also Negotiates",
      "507" => "Insufficient Storage",
      "508" => "Loop Detected",
      "510" => "Not Extended (OBSOLETED)",
      "511" => "Network Authentication Required"
    }.freeze

    SPEC_KEYS = %w[status headers body reason].freeze
    # The body is given whole, so its length is counted and it is never chunked.
    FRAMING = %w[content-length transfer-encoding].freeze

    def self.execute(action, request, response_body_permitted: true, uri: nil, &block)
      raise_for(action) if action.raise_action?

      spec = resolve_spec(action, request)
      code_str = spec[:status].to_i.to_s # strict: allow status is Integer or numeric String
      reason_str = (spec[:reason] || REASONS[code_str] || "").to_s # strict: allow reason is String or nil
      bodyless = !response_body_permitted || bodyless_status?(code_str)
      body_str = bodyless ? nil : body_bytes(spec[:body])
      headers = body_str.nil? ? spec[:headers] : framed(spec[:headers], body_str)
      build_http_response(code_str, reason_str, headers, body_str, response_body_permitted, uri, &block)
    end

    # Bytes without an encoding, as from a real connection.
    def self.body_bytes(body)
      raise ArgumentError, "a response body must be a String: use JSON.generate for a Hash or Array" if body.is_a?(Hash) || body.is_a?(Array)

      body.to_s.b # strict: allow body is String or nil
    end
    private_class_method :body_bytes

    def self.framed(headers, body_str)
      out = {}
      headers&.each { |key, value| out[key.to_s] = value unless FRAMING.include?(key.to_s.downcase) } # strict: allow header keys are String or Symbol
      out["Content-Length"] = body_str.bytesize.to_s
      out
    end
    private_class_method :framed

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

      refuse_unknown_keys(result)

      {
        status: result.fetch(:status, result.fetch("status", action.status)),
        headers: result.fetch(:headers, result.fetch("headers", action.headers)),
        body: result.fetch(:body, result.fetch("body", "")),
        reason: result.fetch(:reason, result.fetch("reason", action.reason))
      }
    end
    private_class_method :resolve_spec

    def self.refuse_unknown_keys(spec)
      unknown = spec.keys.map(&:to_s) - SPEC_KEYS
      raise ArgumentError, "unknown response keys #{unknown.join(", ")}: use status, headers, body and reason" unless unknown.empty?
    end
    private_class_method :refuse_unknown_keys

    def self.bodyless_status?(code_str) = code_str.start_with?("1") || code_str == "204" || code_str == "304"
    private_class_method :bodyless_status?

    def self.build_http_response(code_str, reason_str, headers, body_str, response_body_permitted, uri, &)
      if RUBY_ENGINE == "spinel"
        build_spinel_response(code_str, reason_str, headers, body_str, &)
      else
        build_cruby_response(code_str, reason_str, headers, body_str, response_body_permitted, uri, &)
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

    def self.build_cruby_response(code_str, reason_str, headers, body_str, response_body_permitted, uri, &)
      raw = format_raw_response(code_str, reason_str, headers, body_str)
      io = Net::BufferedIO.new(StringIO.new(raw))
      res = Net::HTTPResponse.read_new(io)
      res.uri = uri # strict: allow Net::HTTPResponse uri writer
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
      append_raw_headers(lines, headers)
      lines << "\r\n"
      raw = lines.b
      raw << body_str unless body_str.nil?
      raw
    end
    private_class_method :format_raw_response

    def self.append_raw_headers(lines, headers)
      return nil if headers.nil?

      headers.each do |key, value|
        append_header_line(lines, key.to_s, value) unless value.nil? # strict: allow header keys are String or Symbol
      end
      nil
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
