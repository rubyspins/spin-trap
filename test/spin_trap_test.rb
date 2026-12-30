require "spin_trap"

puts "version=#{SpinTrap::VERSION}"
puts "no_trap_method=#{SpinTrap.respond_to?(:trap)}"

SpinTrap.reset!
SpinTrap.disable_net_connect!(allow_localhost: true, allow: ["allowed.example", /\.internal\z/])
puts "allow_localhost=#{SpinTrap.registry.net_connect_allowed?("127.0.0.1")}"
puts "allow_ipv6_local=#{SpinTrap.registry.net_connect_allowed?("::1")}"
puts "allow_exact=#{SpinTrap.registry.net_connect_allowed?("allowed.example")}"
puts "allow_regex=#{SpinTrap.registry.net_connect_allowed?("svc.internal")}"
puts "deny_external=#{SpinTrap.registry.net_connect_allowed?("api.example.com")}"

# Exact URI, query order insensitivity, case-insensitive headers, JSON body
stub = SpinTrap.stub_request(:post, "https://api.example.com/v1/messages?b=2&a=1")
  .with(
    headers: { "authorization" => "Bearer tok", "content-type" => "application/json" },
    body: { "text" => "hello", "nested" => { "ok" => true } }
  )
  .to_return(status: 201, body: '{"id":1}')
  .then
  .to_return(status: 202, body: '{"id":2}')

req = SpinTrap::Request.new(
  method: :post,
  uri: "https://api.example.com:443/v1/messages?a=1&b=2",
  headers: { "Authorization" => "Bearer tok", "Content-Type" => "application/json", "User-Agent" => "test" },
  body: '{"nested":{"ok":true},"text":"hello"}'
)
puts "match_exact=#{stub.matches?(req)}"
puts "seq1=#{stub.next_action.status}"
puts "seq2=#{stub.next_action.status}"
puts "seq3_repeat=#{stub.next_action.status}"

# Regex and prefix URI matching
re_stub = SpinTrap.stub_request(:get, %r{\Ahttps://api\.example\.com/items/\d+\z})
prefix_stub = SpinTrap.stub_request(:any, SpinTrap.prefix("https://cdn.example.com/assets/"))
puts "match_regex=#{re_stub.matches?(SpinTrap::Request.new(method: :get, uri: "https://api.example.com/items/42"))}"
puts "match_prefix=#{prefix_stub.matches?(SpinTrap::Request.new(method: :delete, uri: "https://cdn.example.com/assets/a.png"))}"

# Journal & requested?
SpinTrap.registry.record(req)
puts "requested_once=#{SpinTrap.requested?(:post, "https://api.example.com/v1/messages?a=1&b=2", times: 1)}"
puts "requested_twice=#{SpinTrap.requested?(:post, "https://api.example.com/v1/messages?a=1&b=2", times: 2)}"
puts "requested_body=#{SpinTrap.requested?(:post, "https://api.example.com/v1/messages?b=2&a=1", body: { "text" => "hello", "nested" => { "ok" => true } })}"

# Nearest-stub diff formatting
wrong = SpinTrap::Request.new(
  method: :post,
  uri: "https://api.example.com/v1/messages?a=1&b=2",
  headers: { "Authorization" => "Bearer wrong", "Content-Type" => "application/json" },
  body: '{"text":"bye"}'
)
puts SpinTrap.registry.format_unmatched_error(wrong)

SpinTrap.reset!
puts "after_reset=#{SpinTrap.requests.length}"
