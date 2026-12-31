# strict: true

require "net/http"
require "stringio"
require_relative "request"
require_relative "response"

module SpinTrap
  # Prepended onto Net::HTTP to defer connections and route requests through SpinTrap.
  module NetHttpPatch
    def start(&)
      return super unless SpinTrap.enabled? && !@spin_trap_passthrough # strict: allow Net::HTTP#start super dispatch

      raise IOError, "HTTP session already opened" if started?

      @spin_trap_session = true
      return self unless block_given?

      begin
        yield self
      ensure
        @spin_trap_session = false
        do_finish if @started
      end
    end

    # Set for good here; `request` below sets it only while one allowed request runs.
    def spin_trap_let_through
      @spin_trap_passthrough = true
      nil
    end

    def started? = @started || (@spin_trap_session ? true : false)

    def finish
      if @spin_trap_session && !@started
        @spin_trap_session = false
        return nil
      end
      @spin_trap_session = false
      super
    end

    def request(req, body = nil, &block)
      # Net::HTTP#request calls itself through start when the session is not open yet.
      unless SpinTrap.enabled? && !@spin_trap_passthrough # strict: allow the flag is unset until the first real request
        req.body = body unless body.nil? # strict: allow Net::HTTPGenericRequest body writer
        return super(req, &block)
      end

      SpinTrap.handle_net_http(self, req, body, block) do
        @spin_trap_passthrough = true
        begin
          do_start if @spin_trap_session && !@started
          req.body = body unless body.nil? # strict: allow Net::HTTPGenericRequest body writer
          super(req, &block)
        ensure
          @spin_trap_passthrough = false
        end
      end
    end
  end

  # Converts Net::HTTP session + request objects into SpinTrap::Request and dispatches.
  module NetHttpBridge
    def self.handle(http, net_req, body_arg, block)
      request = build_request(http, net_req, body_arg)
      registry = SpinTrap.registry
      stub = registry.match_stub(request)
      if stub
        registry.record(request)
        return ResponseBuilder.execute(stub.next_action, request, response_body_permitted: net_req.response_body_permitted?,
          uri: request_uri(net_req), &block)
      end

      raise NetConnectNotAllowedError, registry.format_unmatched_error(request) unless registry.net_connect_allowed?(request.host)

      registry.record(request)
      yield
    end

    def self.build_request(http, net_req, body_arg)
      Request.new(
        method: net_req.method,
        uri: build_uri(http, net_req.path.to_s),
        headers: extract_headers(net_req),
        body: extract_body(net_req, body_arg)
      )
    end
    private_class_method :build_request

    # What the response's `uri` is: nil when the request was made with a path. Spinel's responses have none.
    def self.request_uri(net_req)
      return nil if RUBY_ENGINE == "spinel"

      net_req.uri # strict: allow Net::HTTPGenericRequest uri reader
    end
    private_class_method :request_uri

    def self.extract_body(net_req, body_arg)
      return body_arg unless body_arg.nil?

      stream = net_req.body_stream # strict: allow Net::HTTPGenericRequest body_stream reader
      unless stream.nil? # strict: allow body_stream may be any reader
        # Read once here, so an allowed request sends the copy.
        content = stream.read.to_s # strict: allow body_stream IO read
        net_req.body_stream = StringIO.new(content) # strict: allow Net::HTTPGenericRequest body_stream writer
        return content
      end

      net_req.body # strict: allow Net::HTTPGenericRequest body reader
    end
    private_class_method :extract_body

    def self.build_uri(http, path)
      return path if path.start_with?("http://", "https://")

      scheme = http.use_ssl? ? "https" : "http"
      host = http.address.to_s
      formatted_host = host.include?(":") && !host.start_with?("[") ? "[#{host}]" : host
      default_port = scheme == "https" ? 443 : 80
      port = http.port.to_i # strict: allow Net::HTTP#port reader
      authority = port == default_port ? formatted_host : "#{formatted_host}:#{port}"
      normalized_path = path.empty? ? "/" : path
      "#{scheme}://#{authority}#{normalized_path}"
    end
    private_class_method :build_uri

    def self.extract_headers(net_req)
      headers = {}
      net_req.each_header { |key, value| headers[key.to_s] = value.to_s } # strict: allow Net::HTTPHeader iteration
      headers
    end
    private_class_method :extract_headers
  end
end

module Net
  class HTTP
    prepend SpinTrap::NetHttpPatch
  end
end
