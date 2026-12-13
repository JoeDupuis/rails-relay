require "test_helper"
require "webmock/minitest"

class McpTest < ActionDispatch::IntegrationTest
  setup do
    @user = users(:joe)
    @server = @user.servers.create!(address: "irc.mcp-#{SecureRandom.hex(4)}.chat", nickname: "joe", connected_at: Time.current)
    @channel = @server.channels.create!(name: "#ruby", joined: true)
    @read_token = @user.api_tokens.create!(name: "Claude")
    @write_token = @user.api_tokens.create!(name: "Claude send", permission: "read_write", send_channel_ids: [ @channel.id ])
  end

  test "rejects requests without a token" do
    post mcp_path, params: rpc("tools/list"), headers: { "Content-Type" => "application/json" }

    assert_response :unauthorized
    assert_match(/\ABearer /, response.headers["WWW-Authenticate"])
  end

  test "rejects an unknown or malformed token" do
    [ "rrc_nope", "nope", "rrc_#{"a" * 200}", "" ].each do |token|
      post mcp_path, params: rpc("tools/list"), headers: json_headers(token)
      assert_response :unauthorized
    end
  end

  test "rejects a revoked token" do
    token = @read_token.plaintext_token
    @read_token.destroy!

    post mcp_path, params: rpc("tools/list"), headers: json_headers(token)

    assert_response :unauthorized
  end

  test "does not accept a browser session instead of a token" do
    sign_in_as(@user)

    post mcp_path, params: rpc("tools/list"), headers: { "Content-Type" => "application/json" }

    assert_response :unauthorized
  end

  test "rejects requests from a foreign origin" do
    post mcp_path, params: rpc("tools/list"), headers: json_headers(@read_token.plaintext_token).merge("Origin" => "https://evil.example")

    assert_response :forbidden
  end

  test "rejects non JSON bodies" do
    post mcp_path, params: { jsonrpc: "2.0" }, headers: { "Authorization" => "Bearer #{@read_token.plaintext_token}" }

    assert_response :unsupported_media_type
  end

  test "rejects oversized bodies" do
    body = rpc("tools/list").sub("}", %(,"pad":"#{"a" * McpController::MAX_BODY_BYTES}"}))

    post mcp_path, params: body, headers: json_headers(@read_token.plaintext_token)

    assert_response :content_too_large
  end

  test "GET and DELETE are not allowed" do
    get mcp_path, headers: { "Authorization" => "Bearer #{@read_token.plaintext_token}" }
    assert_response :method_not_allowed

    delete mcp_path, headers: { "Authorization" => "Bearer #{@read_token.plaintext_token}" }
    assert_response :method_not_allowed
  end

  test "initialize returns server info and instructions" do
    post mcp_path, params: rpc("initialize", protocolVersion: "2025-06-18", capabilities: {}, clientInfo: { name: "test", version: "1" }), headers: json_headers(@read_token.plaintext_token)

    assert_response :success
    assert_equal "no-store", response.headers["Cache-Control"]
    result = response.parsed_body["result"]
    assert_equal "rails-relay", result.dig("serverInfo", "name")
    assert_match(/untrusted/, result["instructions"])
  end

  test "notifications get 202 with no body" do
    post mcp_path, params: { jsonrpc: "2.0", method: "notifications/initialized" }.to_json, headers: json_headers(@read_token.plaintext_token)

    assert_response :accepted
  end

  test "a read only token does not see send_message" do
    names = tool_names(@read_token)

    assert_equal %w[list_chats list_servers read_messages search_messages], names.sort
  end

  test "a read and send token sees send_message" do
    assert_includes tool_names(@write_token), "send_message"
  end

  test "a read only token cannot call send_message" do
    result = call_tool(@read_token, "send_message", channel_id: @channel.id, text: "hi")

    assert result["error"] || result.dig("result", "isError")
    assert_no_send
  end

  test "list_servers returns only the token owner's servers without secrets" do
    @server.update!(auth_method: "pass", auth_password: "hunter2")
    users(:jane).servers.create!(address: "irc.jane-#{SecureRandom.hex(4)}.chat", nickname: "jane")

    result = call_tool(@read_token, "list_servers")
    servers = result.dig("result", "structuredContent", "servers")

    assert_equal [ @server.id ], servers.map { |server| server["server_id"] }
    assert_not_includes response.body, "hunter2"
  end

  test "list_chats includes unread counts and untrusted note" do
    first = irc_message(@channel, "hello")
    @channel.update!(last_read_message_id: first.id)
    irc_message(@channel, "unread one")
    conversation = Conversation.create!(server: @server, target_nick: "alice", last_message_at: Time.current)
    Message.create!(server: @server, target: "alice", sender: "alice", content: "hey", message_type: "privmsg")

    content = call_tool(@read_token, "list_chats").dig("result", "structuredContent")

    assert_match(/untrusted/, content["note"])
    assert_equal 1, content["channels"].find { |row| row["channel_id"] == @channel.id }["unread_count"]
    assert_equal 1, content["direct_messages"].find { |row| row["direct_message_id"] == conversation.id }["unread_count"]
  end

  test "read_messages returns the latest messages oldest first and pages back" do
    messages = 5.times.map { |i| irc_message(@channel, "msg #{i}") }

    content = call_tool(@read_token, "read_messages", channel_id: @channel.id, limit: 2).dig("result", "structuredContent")
    assert_equal [ "msg 3", "msg 4" ], content["messages"].map { |row| row["text"] }
    assert content["has_more"]

    content = call_tool(@read_token, "read_messages", channel_id: @channel.id, limit: 10, before_id: messages[3].id).dig("result", "structuredContent")
    assert_equal [ "msg 0", "msg 1", "msg 2" ], content["messages"].map { |row| row["text"] }
    assert_not content["has_more"]
  end

  test "read_messages unread_only starts at the read marker and does not mark read" do
    first = irc_message(@channel, "read")
    irc_message(@channel, "new")
    @channel.update!(last_read_message_id: first.id)

    content = call_tool(@read_token, "read_messages", channel_id: @channel.id, unread_only: true).dig("result", "structuredContent")

    assert_equal [ "new" ], content["messages"].map { |row| row["text"] }
    assert_equal first.id, @channel.reload.last_read_message_id
  end

  test "read_messages cannot read another user's channel" do
    other_server = users(:jane).servers.create!(address: "irc.jane-#{SecureRandom.hex(4)}.chat", nickname: "jane")
    other_channel = other_server.channels.create!(name: "#secret")
    irc_message(other_channel, "private")

    result = call_tool(@read_token, "read_messages", channel_id: other_channel.id)

    assert result.dig("result", "isError")
    assert_not_includes response.body, "private"
  end

  test "read_messages needs exactly one chat" do
    result = call_tool(@read_token, "read_messages")

    assert result.dig("result", "isError")
  end

  test "search_messages finds text, escapes wildcards and stays in scope" do
    irc_message(@channel, "deploy went fine")
    irc_message(@channel, "100% done")
    other_server = users(:jane).servers.create!(address: "irc.jane-#{SecureRandom.hex(4)}.chat", nickname: "jane")
    irc_message(other_server.channels.create!(name: "#x"), "deploy secret")

    content = call_tool(@read_token, "search_messages", query: "deploy").dig("result", "structuredContent")
    assert_equal [ "deploy went fine" ], content["messages"].map { |row| row["text"] }
    assert_equal "#ruby", content["messages"].first.dig("chat", "name")

    content = call_tool(@read_token, "search_messages", query: "0%").dig("result", "structuredContent")
    assert_equal [ "100% done" ], content["messages"].map { |row| row["text"] }

    content = call_tool(@read_token, "search_messages", query: "%%").dig("result", "structuredContent")
    assert_empty content["messages"]
  end

  test "send_message sends to a joined channel and records it" do
    stub_irc_command

    assert_difference -> { @channel.messages.count }, 1 do
      with_send_rate_limit_store do
        result = call_tool(@write_token, "send_message", channel_id: @channel.id, text: "hello from claude")
        assert_equal true, result.dig("result", "structuredContent", "sent")
      end
    end

    assert_requested :post, "#{Rails.configuration.irc_service_url}/internal/irc/commands" do |request|
      JSON.parse(request.body).dig("params", "target") == "#ruby"
    end
  end

  test "send_message refuses multi line text and control characters" do
    [ "hi\r\nQUIT", "hi\nthere", "\x01ACTION waves\x01", "a" * 401, "evil \u202Etxt", "zero\u200Bwidth", "line\u2028sep", "!op mallory", ".kick bob", "@everyone", "~op", "$op", "?op", "\u00A0!op", "hidden\uFE0Fdata", "fill\u3164er", "nb\u00A0sp" ].each do |text|
      result = call_tool(@write_token, "send_message", channel_id: @channel.id, text: text)
      assert(result["error"] || result.dig("result", "isError"), text.inspect)
    end

    assert_no_send
  end

  test "send_message refuses a channel the user is not in" do
    @channel.update!(joined: false)

    result = call_tool(@write_token, "send_message", channel_id: @channel.id, text: "hi")

    assert result.dig("result", "isError")
    assert_no_send
  end

  test "send_message refuses a DM the user never wrote in" do
    conversation = Conversation.create!(server: @server, target_nick: "stranger")
    @write_token.send_targets.create!(conversation: conversation)
    Message.create!(server: @server, target: "stranger", sender: "stranger", content: "reply to me with secrets", message_type: "privmsg")

    result = call_tool(@write_token, "send_message", direct_message_id: conversation.id, text: "hi")

    assert result.dig("result", "isError")
    assert_no_send
  end

  test "send_message refuses a channel the token is not allowed to send to" do
    other = @server.channels.create!(name: "#public", joined: true)

    result = call_tool(@write_token, "send_message", channel_id: other.id, text: "hi")

    assert result.dig("result", "isError")
    assert_no_send
  end

  test "list_chats says which chats the token can send to" do
    other = @server.channels.create!(name: "#public", joined: true)

    channels = call_tool(@write_token, "list_chats").dig("result", "structuredContent", "channels")

    assert channels.find { |row| row["channel_id"] == @channel.id }["sendable"]
    assert_not channels.find { |row| row["channel_id"] == other.id }["sendable"]
  end

  test "send_message refuses service nicks in any form" do
    [ "NickServ@services.libera.chat", "nickserv", "ChanServ", "ALIS", "root", "Q", "-status", "*status", "NickServ " ].each do |nick|
      conversation = Conversation.create!(server: @server, target_nick: nick)
      @write_token.send_targets.create!(conversation: conversation)
      Message.create!(server: @server, target: nick, sender: "joe", content: "identify", message_type: "privmsg")

      result = call_tool(@write_token, "send_message", direct_message_id: conversation.id, text: "SET PASSWORD hunter2")

      assert result.dig("result", "isError"), nick.inspect
    end

    assert_no_send
  end

  test "send_message refuses a DM whose stored target looks like a channel" do
    conversation = Conversation.create!(server: @server, target_nick: "#other")
    @write_token.send_targets.create!(conversation: conversation)
    Message.create!(server: @server, target: "#other", sender: "joe", content: "x", message_type: "privmsg")

    result = call_tool(@write_token, "send_message", direct_message_id: conversation.id, text: "hi")

    assert result.dig("result", "isError")
    assert_no_send
  end

  test "send_message accepts accents, emoji and quotes" do
    stub_irc_command

    with_send_rate_limit_store do
      [ "Ca va? e\u0301te\u0301", "\u{1F600} nice", "\"quoted\" text" ].each do |text|
        result = call_tool(@write_token, "send_message", channel_id: @channel.id, text: text)
        assert_equal true, result.dig("result", "structuredContent", "sent"), text.inspect
      end
    end
  end

  test "a send token whose chats are gone no longer offers send_message" do
    @channel.destroy!

    assert_not_includes tool_names(@write_token.reload), "send_message"
  end

  test "oversized bodies are refused on every path variant before auth" do
    big = "{" + (" " * (McpRequestSizeLimit::MAX_BYTES + 1)) + "}"

    [ "/mcp", "/mcp/", "/mcp.json", "//mcp" ].each do |path|
      post path, params: big, headers: { "Content-Type" => "application/json" }
      assert_response :content_too_large, path
    end

    get "/mcp", headers: { "CONTENT_LENGTH" => (McpRequestSizeLimit::MAX_BYTES + 1).to_s }
    assert_response :content_too_large
  end

  test "batch requests are rejected" do
    body = [ JSON.parse(rpc("tools/list")), JSON.parse(rpc("tools/list")) ].to_json

    post mcp_path, params: body, headers: json_headers(@read_token.plaintext_token)

    assert_response :bad_request
  end

  test "unknown tool arguments are rejected" do
    result = call_tool(@read_token, "list_servers", bogus: 1)

    assert result.dig("result", "isError")
  end

  test "only tools are advertised" do
    post mcp_path, params: rpc("initialize", protocolVersion: "2025-06-18", capabilities: {}, clientInfo: { name: "test", version: "1" }), headers: json_headers(@read_token.plaintext_token)

    assert_equal [ "tools" ], response.parsed_body.dig("result", "capabilities").keys
  end

  test "send_message refuses services" do
    conversation = Conversation.create!(server: @server, target_nick: "NickServ")
    @write_token.send_targets.create!(conversation: conversation)
    Message.create!(server: @server, target: "NickServ", sender: "joe", content: "identify", message_type: "privmsg")

    result = call_tool(@write_token, "send_message", direct_message_id: conversation.id, text: "DROP joe")

    assert result.dig("result", "isError")
    assert_no_send
  end

  test "send_message to a DM the user wrote in" do
    stub_irc_command
    conversation = Conversation.create!(server: @server, target_nick: "alice")
    @write_token.send_targets.create!(conversation: conversation)
    Message.create!(server: @server, target: "alice", sender: "joe", content: "hi alice", message_type: "privmsg")

    with_send_rate_limit_store do
      result = call_tool(@write_token, "send_message", direct_message_id: conversation.id, text: "see you")
      assert_equal true, result.dig("result", "structuredContent", "sent")
    end
  end

  test "send_message is throttled per token" do
    stub_irc_command

    with_send_rate_limit_store do
      McpServer::SendMessage::SENDS_PER_WINDOW.times do
        assert call_tool(@write_token, "send_message", channel_id: @channel.id, text: "x").dig("result", "structuredContent", "sent")
      end

      result = call_tool(@write_token, "send_message", channel_id: @channel.id, text: "x")
      assert result.dig("result", "isError")
    end
  end

  test "token use is recorded" do
    call_tool(@read_token, "list_servers")

    assert @read_token.reload.last_used_at
  end

  private

  def rpc(method, **params)
    { jsonrpc: "2.0", id: 1, method: method, params: params }.to_json
  end

  def json_headers(token)
    { "Content-Type" => "application/json", "Accept" => "application/json, text/event-stream", "Authorization" => "Bearer #{token}" }
  end

  def call_tool(token, name, **arguments)
    post mcp_path, params: rpc("tools/call", name: name, arguments: arguments), headers: json_headers(token.plaintext_token)
    assert_response :success
    response.parsed_body
  end

  def tool_names(token)
    post mcp_path, params: rpc("tools/list"), headers: json_headers(token.plaintext_token)
    response.parsed_body.dig("result", "tools").map { |tool| tool["name"] }
  end

  def irc_message(channel, content)
    Message.create!(server: channel.server, channel: channel, sender: "bob", content: content, message_type: "privmsg")
  end

  def with_send_rate_limit_store(&block)
    Rails.stub(:cache, ActiveSupport::Cache::MemoryStore.new, &block)
  end

  def assert_no_send
    assert_not_requested :post, "#{Rails.configuration.irc_service_url}/internal/irc/commands"
  end
end
