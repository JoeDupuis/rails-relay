require "test_helper"
require "webmock/minitest"

class ConnectionHealthCheckJobTest < ActiveSupport::TestCase
  setup do
    @user = users(:joe)
    @server = @user.servers.create!(address: "irc.example.com", nickname: "testnick", connected_at: Time.current)
    @channel = @server.channels.create!(name: "#ruby", joined: true)
    @channel.channel_users.create!(nickname: "some_user")

    WebMock.stub_request(:get, %r{/internal/irc/status})
      .to_return(status: 200, body: { status: "ok", connections: [] }.to_json, headers: { "Content-Type" => "application/json" })
  end

  test "marks stale connections as disconnected" do
    assert @server.connected?
    assert @channel.joined?
    assert @channel.channel_users.any?

    ConnectionHealthCheckJob.perform_now

    @server.reload
    @channel.reload

    assert_nil @server.connected_at
    assert_not @channel.joined?
    assert_empty @channel.channel_users
  end

  test "keeps a server that connected while the status check was in flight" do
    late_server = @user.servers.create!(address: "irc.late.example.com", nickname: "latenick")
    WebMock.stub_request(:get, %r{/internal/irc/status}).to_return do
      late_server.update!(connected_at: Time.current)
      { status: 200, body: { status: "ok", connections: [ @server.id ] }.to_json, headers: { "Content-Type" => "application/json" } }
    end

    ConnectionHealthCheckJob.perform_now

    assert late_server.reload.connected?
    assert @server.reload.connected?
  end

  test "leaves connections alone when the IRC service times out" do
    WebMock.stub_request(:get, %r{/internal/irc/status}).to_timeout

    ConnectionHealthCheckJob.perform_now

    assert @server.reload.connected?
    assert @channel.reload.joined?
  end

  test "keeps valid connections connected" do
    WebMock.stub_request(:get, %r{/internal/irc/status})
      .to_return(status: 200, body: { status: "ok", connections: [ @server.id ] }.to_json, headers: { "Content-Type" => "application/json" })

    original_connected_at = @server.connected_at

    ConnectionHealthCheckJob.perform_now

    @server.reload
    assert_equal original_connected_at.to_i, @server.connected_at.to_i
    assert @channel.reload.joined?
  end

  test "handles IRC service unavailable by marking all servers disconnected" do
    other_server = @user.servers.create!(
      address: "other.irc.example.com",
      nickname: "TestNick",
      connected_at: Time.current
    )

    WebMock.stub_request(:get, %r{/internal/irc/status})
      .to_raise(InternalApiClient::ServiceUnavailable.new("Service unavailable"))

    ConnectionHealthCheckJob.perform_now

    assert_nil @server.reload.connected_at
    assert_nil other_server.reload.connected_at
  end

  test "marks a server connected when the IRC service reports it connected" do
    @server.mark_disconnected!
    @server.update_columns(updated_at: 1.minute.ago)
    WebMock.stub_request(:get, %r{/internal/irc/status})
      .to_return(status: 200, body: { status: "ok", connections: [ @server.id ], connected: [ @server.id ] }.to_json, headers: { "Content-Type" => "application/json" })

    ConnectionHealthCheckJob.perform_now

    assert @server.reload.connected?
  end

  test "does not mark connected a server that is still registering" do
    @server.mark_disconnected!
    @server.update_columns(updated_at: 1.minute.ago)
    WebMock.stub_request(:get, %r{/internal/irc/status})
      .to_return(status: 200, body: { status: "ok", connections: [ @server.id ], connected: [] }.to_json, headers: { "Content-Type" => "application/json" })

    ConnectionHealthCheckJob.perform_now

    assert_not @server.reload.connected?
  end

  test "does not mark connected a server disconnected while the status check was in flight" do
    server = @server
    WebMock.stub_request(:get, %r{/internal/irc/status}).to_return do
      server.mark_disconnected!
      { status: 200, body: { status: "ok", connections: [ server.id ], connected: [ server.id ] }.to_json, headers: { "Content-Type" => "application/json" } }
    end

    ConnectionHealthCheckJob.perform_now

    assert_not @server.reload.connected?
  end

  test "restarts connections the user left connected when the IRC service lost them" do
    @server.update!(auto_connect: true)
    start = WebMock.stub_request(:post, %r{/internal/irc/connections})
      .with(body: hash_including("server_id" => @server.id, "user_id" => @user.id))
      .to_return(status: 202)

    ConnectionHealthCheckJob.perform_now

    assert_requested start, times: 1
    assert_not @server.reload.connected?
  end

  test "does not restart servers the user disconnected" do
    @server.update!(auto_connect: false)
    start = WebMock.stub_request(:post, %r{/internal/irc/connections})

    ConnectionHealthCheckJob.perform_now

    assert_not_requested start
  end

  test "does not restart connections the IRC service still has" do
    @server.update!(auto_connect: true)
    WebMock.stub_request(:get, %r{/internal/irc/status})
      .to_return(status: 200, body: { status: "ok", connections: [ @server.id ], connected: [] }.to_json, headers: { "Content-Type" => "application/json" })
    start = WebMock.stub_request(:post, %r{/internal/irc/connections})

    ConnectionHealthCheckJob.perform_now

    assert_not_requested start
  end

  test "waits for the IRC service to come back before restarting connections" do
    @server.update!(auto_connect: true)
    WebMock.stub_request(:get, %r{/internal/irc/status}).to_raise(Errno::ECONNREFUSED)
    start = WebMock.stub_request(:post, %r{/internal/irc/connections})

    ConnectionHealthCheckJob.perform_now

    assert_not_requested start
    assert_not @server.reload.connected?
  end

  test "keeps restarting other servers when one restart fails" do
    @server.update!(auto_connect: true)
    other = @user.servers.create!(address: "irc.other.example.com", nickname: "othernick", auto_connect: true)
    WebMock.stub_request(:post, %r{/internal/irc/connections})
      .with(body: hash_including("server_id" => @server.id))
      .to_raise(Errno::ECONNRESET)
    other_start = WebMock.stub_request(:post, %r{/internal/irc/connections})
      .with(body: hash_including("server_id" => other.id))
      .to_return(status: 202)

    ConnectionHealthCheckJob.perform_now

    assert_requested other_start, times: 1
  end
end
