require "test_helper"
require "webmock/minitest"

class AutoJoinTest < ActionDispatch::IntegrationTest
  setup do
    @user = users(:joe)
    sign_in_as(@user)
    @test_id = SecureRandom.hex(4)

    @server = @user.servers.create!(
      address: "irc-#{@test_id}.example.com",
      port: 6697,
      ssl: true,
      nickname: "testnick"
    )

    stub_request(:post, "#{Rails.configuration.irc_service_url}/internal/irc/commands")
      .to_return(status: 202, body: { parts: [] }.to_json)
  end

  test "connected event triggers auto-join for channels with auto_join=true" do
    auto_channel = Channel.create!(server: @server, name: "#general", auto_join: true)
    Channel.create!(server: @server, name: "#random", auto_join: false)

    general_join = stub_request(:post, "#{Rails.configuration.irc_service_url}/internal/irc/commands")
      .with(body: hash_including(command: "join", params: { channel: "#general" }))
      .to_return(status: 202, body: { parts: [] }.to_json)

    random_join = stub_request(:post, "#{Rails.configuration.irc_service_url}/internal/irc/commands")
      .with(body: hash_including(command: "join", params: { channel: "#random" }))
      .to_return(status: 202, body: { parts: [] }.to_json)

    IrcEventHandler.handle(@server, { type: "connected" })

    assert_requested general_join
    assert_not_requested random_join
  end

  test "server page checks the labelled auto-join box for auto-join channels" do
    Channel.create!(server: @server, name: "#autojoin", auto_join: true, joined: true)
    Channel.create!(server: @server, name: "#manual", auto_join: false, joined: true)

    get server_path(@server)
    assert_response :ok
    assert_select "label.auto-join", text: /Auto-join/, count: 2
    assert_select "label.auto-join input[type=checkbox][checked]", count: 1
  end

  test "server page shows auto-join toggle checkbox for channels" do
    Channel.create!(server: @server, name: "#test", auto_join: false, joined: true)

    get server_path(@server)
    assert_response :ok
    assert_select ".auto-join-form input[type='checkbox']"
  end

  test "channel page shows auto-join toggle" do
    @server.update!(connected_at: Time.current)
    channel = Channel.create!(server: @server, name: "#test", auto_join: false, joined: true)

    get channel_path(channel)
    assert_response :ok
    assert_select ".auto-join-form .auto-join-toggle"
  end

  test "toggling auto-join via PATCH updates channel" do
    channel = Channel.create!(server: @server, name: "#test", auto_join: false, joined: true)
    assert_not channel.auto_join

    patch channel_path(channel), params: { channel: { auto_join: "1" } }
    assert_redirected_to channel_path(channel)

    assert channel.reload.auto_join
  end
end
