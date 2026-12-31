# Changelog

## 0.1.2

- `SpinTrap.let_through(http)` sends one connection's requests for real while everything else stays blocked.

## 0.1.1

- The gem's files have no `# frozen_string_literal: true`: run Ruby with `--enable-frozen-string-literal` to freeze string literals, as Spinel does.

## 0.1.0

First release.

- Blocks every real `Net::HTTP` request as soon as it is loaded, unless a stub or an allowed host matches.
- Compile-time `Net::HTTP` hook (`SpinTrap::NetHttpPatch`) with deferred socket opening so stubbed and blocked requests never open a network connection on CRuby or Spinel.
- `SpinTrap.stub_request` supporting exact, `Regexp`, and `SpinTrap.prefix` URIs, case-insensitive headers, order-insensitive query parameters, and `String`/`Regexp`/JSON/form/`Proc` body matching.
- Static, sequential (`.then`), and dynamic block `.to_return` responses, multi-value headers, streaming `read_body`, bodyless `HEAD`/`204` responses, and `.to_raise` error simulation.
- `SpinTrap.disable_net_connect!(allow_localhost:, allow:)`, `SpinTrap.allow_net_connect!`, `SpinTrap::NetConnectNotAllowedError` with nearest-stub mismatch diffs, `SpinTrap.requests`, `SpinTrap.requested?(..., times:)`, `SpinTrap.reset!`, and `SpinTrap::Transport`.
