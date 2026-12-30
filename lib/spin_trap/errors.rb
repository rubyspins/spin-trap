# frozen_string_literal: true
# strict: true

module SpinTrap
  class Error < StandardError; end

  # Raised when an outbound HTTP request matches no stub and real connections are blocked.
  class NetConnectNotAllowedError < Error; end
end
