require "test_helper"
require "webmock/minitest"

class ChannelsControllerTest < ActionDispatch::IntegrationTest
  setup do
    @user = users(:joe)
    sign_in_as(@user)
    @test_id = SecureRandom.hex(4)

    stub_request(:post, "#{Rails.configuration.irc_service_url}/internal/irc/commands")
      .to_return(status: 202, body: { parts: [] }.to_json, headers: {})
  end

  def unique_address(base = "irc.example")
    "#{base}-#{@test_id}.chat"
  end

  def create_server(address: nil)
    address ||= unique_address
    @user.servers.create!(address: address, nickname: "testnick", connected_at: Time.current)
  end

  def create_channel(server, name: "#ruby", joined: true)
    Channel.create!(server: server, name: name, joined: joined)
  end

  test "GET /channels/:id returns 200" do
    server = create_server
    channel = create_channel(server)

    get channel_path(channel)
    assert_response :ok
  end

  test "GET /channels/:id shows channel name" do
    server = create_server
    channel = create_channel(server, name: "#ruby-test")

    get channel_path(channel)
    assert_response :ok
    assert_match "#ruby-test", response.body
  end

  test "user can only view their own channels" do
    server = create_server
    channel = create_channel(server)

    sign_out
    other_user = users(:jane)
    sign_in_as(other_user)

    get channel_path(channel)
    assert_response :not_found
  end

  test "POST /servers/:server_id/channels sends join command via InternalApiClient" do
    server = create_server

    assert_requested(:post, "#{Rails.configuration.irc_service_url}/internal/irc/commands", times: 0)

    post server_channels_path(server), params: { channel: { name: "#newchannel" } }

    assert_requested(:post, "#{Rails.configuration.irc_service_url}/internal/irc/commands") do |req|
      body = JSON.parse(req.body)
      body["command"] == "join" && body["params"]["channel"] == "#newchannel"
    end
  end

  test "POST /servers/:server_id/channels creates channel record" do
    server = create_server

    assert_difference -> { Channel.count } do
      post server_channels_path(server), params: { channel: { name: "#newchannel" } }
    end
  end

  test "POST /servers/:server_id/channels redirects to channel show" do
    server = create_server

    post server_channels_path(server), params: { channel: { name: "#newchannel" } }

    channel = Channel.last
    assert_redirected_to channel_path(channel)
  end

  test "POST /servers/:server_id/channels finds existing channel instead of creating duplicate" do
    server = create_server
    existing_channel = create_channel(server, name: "#existing", joined: false)

    assert_no_difference -> { Channel.count } do
      post server_channels_path(server), params: { channel: { name: "#existing" } }
    end

    assert_redirected_to channel_path(existing_channel)
  end

  test "POST /servers/:server_id/channels redirects to server with alert when service unavailable" do
    server = create_server
    WebMock.reset!
    stub_request(:post, "#{Rails.configuration.irc_service_url}/internal/irc/commands")
      .to_raise(Errno::ECONNREFUSED)

    post server_channels_path(server), params: { channel: { name: "#newchannel" } }

    assert_redirected_to server_path(server)
    follow_redirect!
    assert_match "IRC service unavailable", response.body
  end

  test "POST /servers/:server_id/channels redirects to server with alert when connection not found" do
    server = create_server
    WebMock.reset!
    stub_request(:post, "#{Rails.configuration.irc_service_url}/internal/irc/commands")
      .to_return(status: 404, body: "", headers: {})

    post server_channels_path(server), params: { channel: { name: "#newchannel" } }

    assert_redirected_to server_path(server)
    follow_redirect!
    assert_match "not connected", response.body
  end

  test "DELETE /channels/:id sends part command via InternalApiClient" do
    server = create_server
    channel = create_channel(server, name: "#leaveme")

    delete channel_path(channel)

    assert_requested(:post, "#{Rails.configuration.irc_service_url}/internal/irc/commands") do |req|
      body = JSON.parse(req.body)
      body["command"] == "part" && body["params"]["channel"] == "#leaveme"
    end
  end

  test "DELETE /channels/:id updates channel joined to false" do
    server = create_server
    channel = create_channel(server, joined: true)

    delete channel_path(channel)

    assert_not channel.reload.joined
  end

  test "DELETE /channels/:id redirects to server show" do
    server = create_server
    channel = create_channel(server)

    delete channel_path(channel)

    assert_redirected_to server_path(server)
  end

  test "DELETE /channels/:id redirects to channel with alert when service unavailable" do
    server = create_server
    channel = create_channel(server)
    WebMock.reset!
    stub_request(:post, "#{Rails.configuration.irc_service_url}/internal/irc/commands")
      .to_raise(Errno::ECONNREFUSED)

    delete channel_path(channel)

    assert_redirected_to channel_path(channel)
    follow_redirect!
    assert_match "IRC service unavailable", response.body
  end

  test "DELETE /channels/:id redirects to server with alert when connection not found" do
    server = create_server
    channel = create_channel(server)
    WebMock.reset!
    stub_request(:post, "#{Rails.configuration.irc_service_url}/internal/irc/commands")
      .to_return(status: 404, body: "", headers: {})

    delete channel_path(channel)

    assert_redirected_to server_path(server)
    follow_redirect!
    assert_match "not connected", response.body
  end

  test "GET /channels/:id loads all messages" do
    server = create_server
    channel = create_channel(server)
    5.times { |i| Message.create!(server: server, channel: channel, sender: "nick", message_type: "privmsg", content: "msg_all_#{i}") }

    get channel_path(channel)
    assert_response :ok
    channel.messages.each do |msg|
      assert_match msg.content, response.body
    end
  end

  test "GET /channels/:id orders messages oldest to newest for display" do
    server = create_server
    channel = create_channel(server)
    old = Message.create!(server: server, channel: channel, sender: "nick", message_type: "privmsg", content: "old_message_first", created_at: 2.hours.ago)
    new_msg = Message.create!(server: server, channel: channel, sender: "nick", message_type: "privmsg", content: "new_message_second", created_at: 1.hour.ago)

    get channel_path(channel)
    assert_response :ok
    old_pos = response.body.index(old.content)
    new_pos = response.body.index(new_msg.content)
    assert old_pos < new_pos, "Old message should appear before new message"
  end

  test "GET /channels/:id displays message timestamps" do
    server = create_server
    channel = create_channel(server)
    Message.create!(server: server, channel: channel, sender: "nick", message_type: "privmsg", content: "timestamped_msg")

    get channel_path(channel)
    assert_response :ok
    assert_select ".message-item .timestamp"
  end

  test "GET /channels/:id groups consecutive messages from the same sender" do
    server = create_server
    channel = create_channel(server)
    Message.create!(server: server, channel: channel, sender: "alice", message_type: "privmsg", content: "first line", created_at: 2.minutes.ago)
    Message.create!(server: server, channel: channel, sender: "alice", message_type: "privmsg", content: "second line", created_at: 1.minute.ago)
    Message.create!(server: server, channel: channel, sender: "bob", message_type: "privmsg", content: "reply")

    get channel_path(channel)
    assert_response :ok
    assert_select ".message-item .avatar", count: 2
    assert_select ".message-item.-continued", count: 1
    assert_select ".message-item.-continued .sender", count: 0
  end

  test "GET /channels/:id marks channel as read" do
    server = create_server
    channel = create_channel(server)
    msg = Message.create!(server: server, channel: channel, sender: "nick", message_type: "privmsg", content: "new message")

    assert_nil channel.last_read_message_id
    assert channel.unread?

    get channel_path(channel)

    assert_equal msg.id, channel.reload.last_read_message_id
    assert_not channel.unread?
  end

  test "GET /channels/:id updates last_read_message_id to latest" do
    server = create_server
    channel = create_channel(server)
    Message.create!(server: server, channel: channel, sender: "nick", message_type: "privmsg", content: "msg1")
    msg2 = Message.create!(server: server, channel: channel, sender: "nick", message_type: "privmsg", content: "msg2")

    get channel_path(channel)

    assert_equal msg2.id, channel.reload.last_read_message_id
  end

  test "POST /servers/:server_id/channels with # prefix works" do
    server = create_server

    post server_channels_path(server), params: { channel: { name: "#test" } }

    channel = Channel.find_by(name: "#test")
    assert channel, "Channel should be created with name #test"
    assert_redirected_to channel_path(channel)
  end

  test "POST /servers/:server_id/channels without # prefix prepends #" do
    server = create_server

    post server_channels_path(server), params: { channel: { name: "test" } }

    channel = Channel.find_by(name: "#test")
    assert channel, "Channel should be created with name #test"
    assert_redirected_to channel_path(channel)

    assert_requested(:post, "#{Rails.configuration.irc_service_url}/internal/irc/commands") do |req|
      body = JSON.parse(req.body)
      body["command"] == "join" && body["params"]["channel"] == "#test"
    end
  end

  test "POST /servers/:server_id/channels with & prefix works" do
    server = create_server

    post server_channels_path(server), params: { channel: { name: "&local" } }

    channel = Channel.find_by(name: "&local")
    assert channel, "Channel should be created with name &local"
    assert_redirected_to channel_path(channel)
  end

  test "POST /servers/:server_id/channels with whitespace is trimmed" do
    server = create_server

    post server_channels_path(server), params: { channel: { name: "  #test  " } }

    channel = Channel.find_by(name: "#test")
    assert channel, "Channel should be created with name #test (trimmed)"
    assert_redirected_to channel_path(channel)
  end

  test "POST /servers/:server_id/channels without prefix and with whitespace" do
    server = create_server

    post server_channels_path(server), params: { channel: { name: "  test  " } }

    channel = Channel.find_by(name: "#test")
    assert channel, "Channel should be created with name #test (trimmed and prefixed)"
    assert_redirected_to channel_path(channel)
  end

  test "GET /channels/:id when not joined shows disabled input" do
    server = create_server
    channel = create_channel(server, joined: false)

    get channel_path(channel)

    assert_response :ok
    assert_select ".message-input .field[disabled]"
  end

  test "GET /channels/:id when not joined shows not in channel message" do
    server = create_server
    channel = create_channel(server, joined: false)

    get channel_path(channel)

    assert_response :ok
    assert_match "not in this channel", response.body
  end

  test "GET /channels/:id when not joined shows Join button" do
    server = create_server
    channel = create_channel(server, joined: false)

    get channel_path(channel)

    assert_response :ok
    assert_select "form[action='#{server_channels_path(server)}'] input[value='Join']"
    assert_select "form[action='#{channel_path(channel)}'][method='post'] input[name='_method'][value='delete']", count: 0
  end

  test "GET /channels/:id when joined shows Leave button" do
    server = create_server
    channel = create_channel(server, joined: true)

    get channel_path(channel)

    assert_response :ok
    assert_select "form[action='#{channel_path(channel)}'][method='post'] input[name='_method'][value='delete']"
  end

  test "PATCH /channels/:id updates auto_join" do
    server = create_server
    channel = create_channel(server, joined: true)
    assert_equal false, channel.auto_join

    patch channel_path(channel), params: { channel: { auto_join: true } }

    assert_redirected_to channel_path(channel)
    assert_equal true, channel.reload.auto_join
  end

  test "PATCH /channels/:id can disable auto_join" do
    server = create_server
    channel = Channel.create!(server: server, name: "#ruby", joined: true, auto_join: true)

    patch channel_path(channel), params: { channel: { auto_join: false } }

    assert_redirected_to channel_path(channel)
    assert_equal false, channel.reload.auto_join
  end

  test "user cannot create channel on another user's server" do
    server = create_server
    sign_in_as(users(:jane))

    post server_channels_path(server), params: { channel: { name: "#hacked" } }
    assert_response :not_found
  end

  test "user cannot update another user's channel" do
    server = create_server
    channel = create_channel(server)
    sign_in_as(users(:jane))

    patch channel_path(channel), params: { channel: { auto_join: true } }
    assert_response :not_found
  end

  test "user cannot destroy another user's channel" do
    server = create_server
    channel = create_channel(server)
    sign_in_as(users(:jane))

    delete channel_path(channel)
    assert_response :not_found
  end
end
