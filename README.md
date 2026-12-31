# SpinTrap

Fake HTTP responses in tests, and block real requests.

A CRuby and [Spinel](https://github.com/rubyspins/spinel) replacement for `webmock` over `Net::HTTP`, with zero external runtime dependencies.

```ruby
# Gemfile: gem "spin-trap"
require "spin_trap"

SpinTrap.stub_request(:post, "https://api.example.com/v1/messages")
  .with(
    headers: { "authorization" => "Bearer tok", "content-type" => "application/json" },
    query: { "dry_run" => "1" },
    body: { "text" => "hello" }
  )
  .to_return(status: 201, headers: { "content-type" => "application/json" }, body: '{"id":1}')

res = Net::HTTP.post(
  URI("https://api.example.com/v1/messages?dry_run=1"),
  '{"text":"hello"}',
  { "Authorization" => "Bearer tok", "Content-Type" => "application/json" }
)

SpinTrap.requested?(:post, "https://api.example.com/v1/messages?dry_run=1", times: 1) # => true
SpinTrap.requests.size # => 1
SpinTrap.reset!
```

Load it only in tests. From then on every `Net::HTTP` request without a stub raises `SpinTrap::NetConnectNotAllowedError`. `SpinTrap.disable_net_connect!(allow_localhost: true, allow: ["db.example.com"])` lets some hosts through, and `SpinTrap.allow_net_connect!` lets all through. `SpinTrap.let_through(http)` does it for one `Net::HTTP` connection, before `start`, whatever the stubs. `SpinTrap.reset!` clears stubs and recorded requests, and keeps that choice.

## Matching, sequences, and errors

- **Methods & URIs:** `:any`, `:get`, `:post`, `:put`, `:patch`, `:delete`, `:head`, `:options`, `:trace`; exact `String`/`URI` (default ports normalized, query params order-insensitive), `Regexp`, or `SpinTrap.prefix("https://cdn.example.com/assets/")`.
- **Headers, query, body:** case-insensitive header subset matching, order-insensitive query matching, and exact `String`, `Regexp`, `Hash` or `Array` (JSON, or a form when that is the content type), or `Proc` body matching.
- **Sequential & dynamic responses:** chain `.to_return(...).then.to_return(...)` (the last response repeats once exhausted) or pass a block `.to_return { |req| { status: 200, body: req.uri_string } }`. A body is a `String`; its `Content-Length` is filled in.
- **Simulated failures:** `.to_raise(Timeout::Error, "timed out")` or `.to_raise(Errno::ECONNREFUSED)`.
- **Unmatched requests:** raise `SpinTrap::NetConnectNotAllowedError` with the request signature and a diff against the nearest registered stub.
- **Injectable transport:** `SpinTrap::Transport.new.call(method: :get, uri: "...")` dispatches through the same registry for clients that accept an explicit transport.

## How it hooks `Net::HTTP`

`spin-trap` uses a compile-time `prepend SpinTrap::NetHttpPatch` inside `class Net::HTTP` (AOT-safe on Spinel without dynamic receiver mutation or method rewriting). When enabled, `start` defers opening the TCP/TLS socket until `request` runs: stubbed or blocked requests never touch the network, while allowed hosts (`allow_localhost: true`, `allow:`, or `allow_net_connect!`) open the real socket and call `super`. A refused connection therefore raises at the request, not at `start`. Call `SpinTrap.disable!` to bypass interception completely.

## Scope

In 0.1.0: `Net::HTTP` interception, request matching, static/sequential/block responses, error simulation, request journal assertions, outbound network blocking, and `SpinTrap::Transport`.

Left out: Faraday/Typhoeus/Excon/Patron/Curb adapters, cassette recording and replay (`spin-reel`), and global RSpec DSL helpers. Clients that open their own sockets are neither faked nor blocked. A response's `uri` is set on CRuby only, as Spinel's `Net::HTTP` has none.

## Verify

```sh
bundle install
./bin/verify --index
./bin/lint
./bin/strict
```

## License

MIT — see [LICENSE](LICENSE).
