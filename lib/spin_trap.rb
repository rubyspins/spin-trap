# strict: true

require_relative "spin_trap/version"
require_relative "spin_trap/errors"
require_relative "spin_trap/prefix"
require_relative "spin_trap/request"
require_relative "spin_trap/matcher"
require_relative "spin_trap/stub"
require_relative "spin_trap/registry"
require_relative "spin_trap/response"
require_relative "spin_trap/net_http"
require_relative "spin_trap/transport"

# Fake HTTP responses in tests, and block real requests.
module SpinTrap
  REGISTRY = Registry.new
  REGISTRY.enable!

  def self.registry = REGISTRY
  def self.enable! = REGISTRY.enable!

  def self.disable! = REGISTRY.disable!
  def self.enabled? = REGISTRY.enabled?
  def self.disable_net_connect!(allow_localhost: false, allow: nil) = REGISTRY.disable_net_connect!(allow_localhost:, allow:)
  def self.allow_net_connect! = REGISTRY.allow_net_connect!

  # Sends what this one connection asks for real, while the rest stays blocked. Call it before `start`.
  def self.let_through(http)
    http.spin_trap_let_through # strict: allow Net::HTTP with NetHttpPatch prepended
    nil
  end

  def self.stub_request(method, uri) = REGISTRY.stub_request(method, uri)
  def self.prefix(value) = Prefix.new(value)
  def self.requests = REGISTRY.requests

  def self.requested?(method, uri, times: nil, headers: nil, query: nil, body: nil, &block)
    REGISTRY.requested?(method, uri, times:, headers:, query:, body:, &block)
  end

  def self.reset! = REGISTRY.reset!

  def self.handle_net_http(http, net_req, body_arg, block, &) = NetHttpBridge.handle(http, net_req, body_arg, block, &)
end
