require "spin_trap"
require "net/http"
require "socket"
require "stringio"
require "timeout"

puts "version=#{SpinTrap::VERSION}"
puts "no_trap_method=#{SpinTrap.respond_to?(:trap)}"

def refusal
  yield
  "missed"
rescue StandardError => e
  "#{e.class}: #{e.message.lines.first.to_s.strip}"
end

# 0. Blocked from the start, with nothing set up
puts "default=#{refusal { Net::HTTP.get(URI("http://127.0.0.1:9/")) }}"

SpinTrap.disable_net_connect!(allow_localhost: true)

# 1. Exact URI, query order insensitivity, case-insensitive headers, JSON body, multi-value headers
SpinTrap.stub_request(:post, "https://api.example.com/v1/messages?b=2&a=1")
  .with(
    headers: { "authorization" => "Bearer tok", "content-type" => "application/json" },
    body: { "text" => "hello", "nested" => { "ok" => true } }
  )
  .to_return(
    status: 201,
    headers: { "Content-Type" => "application/json", "Set-Cookie" => ["a=1", "b=2"] },
    body: '{"id":1}'
  )

res = Net::HTTP.post(
  URI("https://api.example.com/v1/messages?a=1&b=2"),
  '{"nested":{"ok":true},"text":"hello"}',
  { "Authorization" => "Bearer tok", "Content-Type" => "application/json" }
)
puts "post_class=#{res.class}"
puts "post_code=#{res.code} #{res.message}"
puts "post_ct=#{res["content-type"]}"
puts "post_cookies=#{res.get_fields("set-cookie").join(";")}"
puts "post_body=#{res.body}"

# 2. Unmatched request raises NetConnectNotAllowedError with nearest-stub diff
begin
  Net::HTTP.post(
    URI("https://api.example.com/v1/messages?a=1&b=2"),
    '{"text":"bye"}',
    { "Authorization" => "Bearer wrong", "Content-Type" => "application/json" }
  )
  puts "unmatched=missed"
rescue SpinTrap::NetConnectNotAllowedError => e
  puts e.message
end

# 3. Regex URI, Prefix URI, dynamic response block, streaming read_body, HEAD / 204 bodyless
SpinTrap.stub_request(:get, %r{\Ahttps://api\.example\.com/items/\d+\z})
  .to_return { |req| { status: 200, headers: { "X-Seen" => req.uri_string }, body: "item:#{req.uri_string.split("/").last}" } }

item_res = Net::HTTP.get_response(URI("https://api.example.com/items/42"))
puts "regex_body=#{item_res.body} seen=#{item_res["x-seen"]}"

SpinTrap.stub_request(:any, SpinTrap.prefix("https://cdn.example.com/assets/"))
  .to_return(status: 200, body: "streamed-bytes")

chunks = []
Net::HTTP.start("cdn.example.com", 443, use_ssl: true) do |http|
  http.request_get("/assets/logo.png") { |r| r.read_body { |c| chunks << c } }
end
puts "stream_chunks=#{chunks.join}"

SpinTrap.stub_request(:head, "https://api.example.com/ping").to_return(status: 200, body: "ignored")
SpinTrap.stub_request(:delete, "https://api.example.com/items/42").to_return(status: 204)
head_res = Net::HTTP.start("api.example.com", 443, use_ssl: true) { |h| h.head("/ping") }
del_res = Net::HTTP.start("api.example.com", 443, use_ssl: true) { |h| h.delete("/items/42") }
puts "head_body=#{head_res.code} #{head_res.body.inspect}"
puts "del_body=#{del_res.code} #{del_res.body.inspect}"

# 4. Sequential responses repeat last response once exhausted
SpinTrap.stub_request(:get, "https://api.example.com/seq")
  .to_return(status: 200, body: "first")
  .then
  .to_return(status: 202, body: "second")

puts "seq1=#{Net::HTTP.get(URI("https://api.example.com/seq"))}"
puts "seq2=#{Net::HTTP.get(URI("https://api.example.com/seq"))}"
puts "seq3=#{Net::HTTP.get(URI("https://api.example.com/seq"))}"

# 5. Simulated network errors via to_raise
SpinTrap.stub_request(:get, "https://api.example.com/timeout").to_raise(Timeout::Error, "timed out")
SpinTrap.stub_request(:get, "https://api.example.com/refused").to_raise(Errno::ECONNREFUSED)

begin
  Net::HTTP.get(URI("https://api.example.com/timeout"))
  puts "timeout=missed"
rescue Timeout::Error => e
  puts "timeout=#{e.class} #{e.message}"
end

begin
  Net::HTTP.get(URI("https://api.example.com/refused"))
  puts "refused=missed"
rescue Errno::ECONNREFUSED => e
  puts "refused=#{e.class}"
end

# 6. Injectable Transport adapter
transport = SpinTrap::Transport.new
t_res = transport.call(method: :get, uri: "https://api.example.com/items/99")
puts "transport=#{t_res.code} #{t_res.body}"

# 7. Real loopback server allowed with allow_localhost: true, while external hosts stay blocked
server = TCPServer.new("127.0.0.1", 0)
port = server.addr[1]
thread = Thread.new do
  sock = server.accept
  while (line = sock.gets)
    break if line.strip.empty?
  end
  sock.write("HTTP/1.1 200 OK\r\nContent-Length: 4\r\nConnection: close\r\n\r\npong")
  sock.close
end
local_res = Net::HTTP.get_response(URI("http://127.0.0.1:#{port}/health"))
thread.join
server.close
puts "localhost=#{local_res.code} #{local_res.body}"

# 8. Journal assertions (requested? with times:, headers:, body:) and reset!
puts "req_post_1=#{SpinTrap.requested?(:post, "https://api.example.com/v1/messages?b=2&a=1", times: 1, headers: { "Authorization" => "Bearer tok" }, body: { "text" => "hello", "nested" => { "ok" => true } })}"
puts "req_post_2=#{SpinTrap.requested?(:post, "https://api.example.com/v1/messages?b=2&a=1", times: 2)}"
puts "req_seq_3=#{SpinTrap.requested?(:get, "https://api.example.com/seq", times: 3)}"
puts "req_count=#{SpinTrap.requests.length}"

SpinTrap.reset!
puts "after_reset=#{SpinTrap.requests.length}"
puts "after_reset_requested=#{SpinTrap.requested?(:get, "https://api.example.com/seq")}"

# 9. body_stream matching and block predicate matcher
SpinTrap.stub_request(:post, "https://api.example.com/upload")
  .with(body: "stream-payload") { |req| req.headers["x-upload"] == "yes" }
  .to_return(status: 201, body: "uploaded")

upload_req = Net::HTTP::Post.new("/upload", { "X-Upload" => "yes", "Content-Length" => "14" })
upload_req.body_stream = StringIO.new("stream-payload")
upload_res = Net::HTTP.start("api.example.com", 443, use_ssl: true) { |h| h.request(upload_req) }
puts "body_stream=#{upload_res.code} #{upload_res.body}"

# 10. allow:, allow_net_connect!, and disable! against real loopback server
server2 = TCPServer.new("127.0.0.1", 0)
port2 = server2.addr[1]
thread2 = Thread.new do
  3.times do |i|
    sock = server2.accept
    while (line = sock.gets)
      break if line.strip.empty?
    end
    sock.write("HTTP/1.1 200 OK\r\nContent-Length: 3\r\nConnection: close\r\n\r\nok#{i}")
    sock.close
  end
end

SpinTrap.disable_net_connect!(allow: ["127.0.0.1"])
r_allow = Net::HTTP.get(URI("http://127.0.0.1:#{port2}/a"))
SpinTrap.allow_net_connect!
r_open = Net::HTTP.get(URI("http://127.0.0.1:#{port2}/b"))
SpinTrap.disable_net_connect!
SpinTrap.disable!
r_disabled = Net::HTTP.get(URI("http://127.0.0.1:#{port2}/c"))
thread2.join
server2.close
SpinTrap.enable!
puts "modes=#{r_allow},#{r_open},#{r_disabled}"

# 11. A request on a session that was never started is counted once, and an allowed stream arrives whole
class OnceStream
  def initialize(text) = @text = text

  def read
    text = @text
    @text = ""
    text
  end
end

SpinTrap.reset!
SpinTrap.disable_net_connect!(allow_localhost: true)
server3 = TCPServer.new("127.0.0.1", 0)
port3 = server3.addr[1]
received = []
thread3 = Thread.new do
  2.times do
    sock = server3.accept
    length = 0
    while (line = sock.gets)
      break if line.strip.empty?

      length = line.split(":").last.to_i if line.downcase.start_with?("content-length:")
    end
    received << (length > 0 ? sock.read(length) : "")
    sock.write("HTTP/1.1 200 OK\r\nContent-Length: 2\r\nConnection: close\r\n\r\nok")
    sock.close
  end
end
Net::HTTP.new("127.0.0.1", port3).request(Net::HTTP::Get.new("/once"))
puts "unstarted_count=#{SpinTrap.requests.length}"
stream_req = Net::HTTP::Post.new("/stream", { "Content-Length" => "7" })
stream_req.body_stream = OnceStream.new("payload")
Net::HTTP.start("127.0.0.1", port3) { |h| h.request(stream_req) }
thread3.join
server3.close
puts "stream_sent=#{received.last}"

# 12. Matcher blocks may use SpinTrap; JSON arrays and forms
base = "https://api.example.com"
SpinTrap.reset!
SpinTrap.stub_request(:get, "#{base}/journal").with { |_req| SpinTrap.requests.empty? }.to_return(body: "seen")
puts "block_uses_journal=#{Net::HTTP.get(URI("#{base}/journal"))}"
SpinTrap.stub_request(:post, "#{base}/array").with(body: [1, { "a" => 2 }]).to_return(body: "array")
puts "json_array=#{Net::HTTP.post(URI("#{base}/array"), '[1,{"a":2}]').body}"
SpinTrap.stub_request(:post, "#{base}/form").with(body: { "b" => "x y", "a" => 1 }).to_return(body: "form")
puts "form=#{Net::HTTP.post_form(URI("#{base}/form"), { "a" => "1", "b" => "x y" }).body}"
puts "form_other=#{refusal { Net::HTTP.post_form(URI("#{base}/form"), { "a" => "2", "b" => "x y" }) }}"

# 13. Responses: framing headers, bytes, reasons, and mistakes in a stub
SpinTrap.stub_request(:get, "#{base}/framing")
  .to_return(status: 405, headers: { "Transfer-Encoding" => "chunked", "content-length" => "99" }, body: "日本")
framed = Net::HTTP.get_response(URI("#{base}/framing"))
puts "framing=#{framed.message} #{framed["content-length"]} #{framed["transfer-encoding"].inspect} #{framed.body.encoding}"
SpinTrap.stub_request(:get, "#{base}/hash").to_return(body: { "id" => 1 })
puts "hash_body=#{refusal { Net::HTTP.get(URI("#{base}/hash")) }}"
SpinTrap.stub_request(:get, "#{base}/keys").to_return { |_req| { "id" => 1 } }
puts "unknown_keys=#{refusal { Net::HTTP.get(URI("#{base}/keys")) }}"
twice = Net::HTTP.new("api.example.com", 443)
twice.start
puts "double_start=#{refusal { twice.start }}"
twice.finish

# 14. One connection let through, stubbed or not, while the rest stays blocked
server4 = TCPServer.new("127.0.0.1", 0)
port4 = server4.addr[1]
thread4 = Thread.new do
  2.times do |i|
    sock = server4.accept
    while (line = sock.gets)
      break if line.strip.empty?
    end
    sock.write("HTTP/1.1 200 OK\r\nContent-Length: 5\r\nConnection: close\r\n\r\nreal#{i}")
    sock.close
  end
end
SpinTrap.reset!
SpinTrap.disable_net_connect!
SpinTrap.stub_request(:get, "http://127.0.0.1:#{port4}/").to_return(body: "stub")
open_http = Net::HTTP.new("127.0.0.1", port4)
SpinTrap.let_through(open_http)
puts "let_through=#{open_http.start { |h| h.get("/").body }} #{open_http.get("/").body}"
puts "still_stubbed=#{Net::HTTP.get(URI("http://127.0.0.1:#{port4}/"))}"
puts "still_blocked=#{refusal { Net::HTTP.get(URI("http://127.0.0.1:#{port4}/other")) }.start_with?("SpinTrap::NetConnectNotAllowedError")}"
thread4.join
server4.close
