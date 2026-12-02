require "test_helper"
require "webmock/minitest"

class ConnectionsControllerTest < ActionDispatch::IntegrationTest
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
  end

  test "POST /servers/:id/connection calls InternalApiClient with correct params" do
    stub_request(:post, "http://localhost:3000/internal/irc/connections")
      .with(
        body: hash_including(
          "server_id" => @server.id,
          "user_id" => @user.id,
          "config" => hash_including(
            "address" => @server.address,
            "port" => @server.port,
            "ssl" => @server.ssl,
            "nickname" => @server.nickname
          )
        ),
        headers: { "Authorization" => /Bearer .+/ }
      )
      .to_return(status: 201, body: "{}", headers: { "Content-Type" => "application/json" })

    post server_connection_path(@server)
    assert_redirected_to server_path(@server)
    assert_equal "Connecting...", flash[:notice]
  end

  test "POST /servers/:id/connection remembers to keep the server connected" do
    stub_request(:post, "http://localhost:3000/internal/irc/connections").to_return(status: 202)

    post server_connection_path(@server)

    assert @server.reload.auto_connect?
  end

  test "DELETE /servers/:id/connection stops keeping the server connected" do
    @server.update!(auto_connect: true, connected_at: Time.current)
    stub_request(:delete, "http://localhost:3000/internal/irc/connections/#{@server.id}").to_return(status: 200)

    delete server_connection_path(@server)

    assert_not @server.reload.auto_connect?
  end

  test "POST /servers/:id/connection handles service unavailable" do
    stub_request(:post, "http://localhost:3000/internal/irc/connections")
      .to_raise(Errno::ECONNREFUSED)

    post server_connection_path(@server)
    assert_redirected_to server_path(@server)
    assert_equal "IRC service unavailable", flash[:alert]
  end

  test "DELETE /servers/:id/connection calls InternalApiClient" do
    stub_request(:delete, "http://localhost:3000/internal/irc/connections/#{@server.id}")
      .with(headers: { "Authorization" => /Bearer .+/ })
      .to_return(status: 200, body: "{}", headers: { "Content-Type" => "application/json" })

    delete server_connection_path(@server)
    assert_redirected_to server_path(@server)
    assert_nil flash[:notice]
  end

  test "DELETE /servers/:id/connection marks the server disconnected" do
    @server.update!(connected_at: Time.current)
    channel = @server.channels.create!(name: "#ruby", joined: true)
    stub_request(:delete, "http://localhost:3000/internal/irc/connections/#{@server.id}")
      .to_return(status: 200)

    delete server_connection_path(@server)

    assert_redirected_to server_path(@server)
    assert_not @server.reload.connected?
    assert_not channel.reload.joined?
  end

  test "DELETE /servers/:id/connection reports an IRC service error" do
    @server.update!(connected_at: Time.current)
    stub_request(:delete, "http://localhost:3000/internal/irc/connections/#{@server.id}")
      .to_return(status: 500)

    delete server_connection_path(@server)

    assert_redirected_to server_path(@server)
    assert_equal "IRC service unavailable", flash[:alert]
  end

  test "DELETE /servers/:id/connection handles service unavailable" do
    stub_request(:delete, "http://localhost:3000/internal/irc/connections/#{@server.id}")
      .to_raise(Errno::ECONNREFUSED)

    delete server_connection_path(@server)
    assert_redirected_to server_path(@server)
    assert_equal "IRC service unavailable", flash[:alert]
  end

  test "user cannot create connection for another user's server" do
    sign_in_as(users(:jane))

    post server_connection_path(@server)
    assert_response :not_found
  end

  test "user cannot destroy connection for another user's server" do
    sign_in_as(users(:jane))

    delete server_connection_path(@server)
    assert_response :not_found
  end
end
