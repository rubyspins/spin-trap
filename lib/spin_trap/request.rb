# frozen_string_literal: true
# strict: true

require "uri"

module SpinTrap
  # Normalized representation of an outbound HTTP request.
  class Request
    attr_reader :method, :uri, :headers, :body, :host, :uri_string, :base_uri

    def initialize(method:, uri:, headers: nil, body: nil)
      @method = normalize_method(method)
      parsed = normalize_uri(uri)
      @uri = parsed
      @uri_string = parsed.to_s # strict: allow URI.parse returns polymorphic URI subclass
      @host = parsed.host.to_s # strict: allow URI subclass method
      @base_uri = build_base_uri(parsed)
      @query = parsed.query.to_s # strict: allow URI subclass method
      @headers = normalize_headers(headers)
      @body = body.nil? ? "" : body.to_s # strict: allow body may be String or nil
    end

    def query_pairs
      return [] if @query.empty?

      URI.decode_www_form(@query)
    end

    def form? = (@headers["content-type"] || "").downcase.start_with?("application/x-www-form-urlencoded")

    def signature = "#{@method.to_s.upcase} #{@uri_string}"

    private

    def normalize_method(value)
      text = value.to_s.strip.downcase # strict: allow accepts Symbol or String
      raise ArgumentError, "method must not be empty" if text.empty?

      text.to_sym
    end

    def normalize_uri(value)
      return value if value.is_a?(URI::Generic) # strict: allow accepts String or URI

      URI.parse(value.to_s) # strict: allow accepts String or URI
    end

    def normalize_headers(raw)
      result = {}
      return result if raw.nil?

      raw.each do |key, value|
        next if value.nil?

        result[key.to_s.downcase] = format_header_value(value) # strict: allow header keys are String or Symbol
      end
      result
    end

    def format_header_value(value)
      return value.join(", ") if value.is_a?(Array) # strict: allow header values may be String or Array

      value.to_s # strict: allow header value may be String or Integer
    end

    def build_base_uri(parsed)
      scheme = parsed.scheme.to_s.downcase # strict: allow URI subclass method
      authority = format_authority(scheme, @host.downcase, parsed.port.to_i) # strict: allow URI subclass method
      raw_path = parsed.path.to_s # strict: allow URI subclass method
      path = raw_path.empty? ? "/" : raw_path
      "#{scheme}://#{authority}#{path}"
    end

    def format_authority(scheme, host_name, port)
      formatted_host = host_name.include?(":") && !host_name.start_with?("[") ? "[#{host_name}]" : host_name
      default_port = scheme == "https" ? 443 : 80
      return formatted_host if port == 0 || port == default_port

      "#{formatted_host}:#{port}"
    end
  end
end
