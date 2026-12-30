require_relative "lib/spin_trap/version"

Gem::Specification.new do |spec|
  spec.name = "spin-trap"
  spec.version = SpinTrap::VERSION
  spec.authors = ["Ruby Spins contributors"]
  spec.summary = "Fake HTTP responses in tests, and block real requests on CRuby and Spinel"
  spec.description = "A CRuby and Spinel replacement for webmock over Net::HTTP: stub requests, " \
                     "match headers/query/JSON bodies, simulate errors, assert outbound calls, and block real connections."
  spec.license = "MIT"
  spec.homepage = "https://github.com/rubyspins/spin-trap"
  spec.metadata = {
    "changelog_uri" => "https://github.com/rubyspins/spin-trap/blob/main/CHANGELOG.md",
    "source_code_uri" => "https://github.com/rubyspins/spin-trap",
    "rubygems_mfa_required" => "true"
  }
  spec.required_ruby_version = ">= 3.4"

  # Explicit file list works before the first git commit and ships both require spellings.
  spec.files = [
    "CHANGELOG.md",
    "LICENSE",
    "README.md",
    "spin.toml",
    "spin-trap.rb",
    "spin_trap.rb",
    *Dir.glob("lib/**/*.rb", base: __dir__).sort,
    *Dir.glob("sig/**/*.rbs", base: __dir__).sort
  ].uniq
  spec.require_paths = ["lib"]
  # rbs -I sig validate checks the signatures in sig/ (bin/verify runs it).
  spec.add_development_dependency "rbs", ">= 3.4", "< 5"
end
