require "test_helper"

class ApiTokensControllerTest < ActionDispatch::IntegrationTest
  setup do
    @user = users(:joe)
    sign_in_as(@user)
  end

  test "requires sign in" do
    sign_out

    get api_tokens_path

    assert_redirected_to new_session_path
  end

  test "creating a token shows it once and stores only a digest" do
    assert_difference -> { @user.api_tokens.count }, 1 do
      post api_tokens_path, params: { api_token: { name: "Claude", permission: "read" } }
    end

    assert_response :created
    assert_equal "no-store", response.headers["Cache-Control"]
    token = response.body[/rrc_[1-9A-HJ-NP-Za-km-z]{43}/]
    assert token
    api_token = @user.api_tokens.last
    assert_not_equal token, api_token.token_digest
    assert_equal api_token, ApiToken.authenticate(token)
    assert api_token.read?

    get api_tokens_path
    assert_not_includes response.body, token
  end

  test "defaults to read only and rejects unknown permissions" do
    post api_tokens_path, params: { api_token: { name: "Claude" } }
    assert @user.api_tokens.last.read?

    assert_no_difference -> { ApiToken.count } do
      post api_tokens_path, params: { api_token: { name: "Claude", permission: "admin" } }
    end
    assert_response :unprocessable_entity
  end

  test "revoking a token" do
    api_token = @user.api_tokens.create!(name: "Claude")

    delete api_token_path(api_token)

    assert_redirected_to api_tokens_path
    assert_not ApiToken.exists?(api_token.id)
  end

  test "cannot revoke or see another user's token" do
    other = users(:jane).api_tokens.create!(name: "Jane's token")

    get api_tokens_path
    assert_not_includes response.body, "Jane&#39;s token"

    delete api_token_path(other)
    assert_response :not_found
    assert ApiToken.exists?(other.id)
  end

  test "a read and send token needs chats and only accepts the user's own" do
    server = @user.servers.create!(address: "irc.tokens-#{SecureRandom.hex(4)}.chat", nickname: "joe")
    channel = server.channels.create!(name: "#mine", joined: true)
    jane_server = users(:jane).servers.create!(address: "irc.jane-#{SecureRandom.hex(4)}.chat", nickname: "jane")
    jane_channel = jane_server.channels.create!(name: "#hers", joined: true)

    get new_api_token_path
    assert_response :success
    assert_includes response.body, "#mine"
    assert_not_includes response.body, "#hers"

    assert_no_difference -> { ApiToken.count } do
      post api_tokens_path, params: { api_token: { name: "Claude", permission: "read_write" } }
    end
    assert_response :unprocessable_entity

    assert_no_difference -> { ApiToken.count } do
      post api_tokens_path, params: { api_token: { name: "Claude", permission: "read_write", send_channel_ids: [ jane_channel.id ] } }
    end

    post api_tokens_path, params: { api_token: { name: "Claude", permission: "read_write", send_channel_ids: [ channel.id, jane_channel.id ] } }
    api_token = @user.api_tokens.last
    assert_equal [ channel ], api_token.send_targets.map(&:chat)
    assert api_token.can_send_to?(channel)
    assert_not api_token.can_send_to?(jane_channel)
  end

  test "validating twice does not duplicate send targets" do
    server = @user.servers.create!(address: "irc.dup-#{SecureRandom.hex(4)}.chat", nickname: "joe")
    channel = server.channels.create!(name: "#mine", joined: true)
    api_token = @user.api_tokens.new(name: "Claude", permission: "read_write", send_channel_ids: [ channel.id.to_s ])

    assert api_token.valid?
    api_token.save!

    assert_equal 1, api_token.send_targets.count
  end

  test "resetting the password revokes tokens" do
    @user.api_tokens.create!(name: "Claude")
    token = @user.password_reset_token

    put password_path(token), params: { password: "newpassword123", password_confirmation: "newpassword123" }

    assert_empty @user.api_tokens.reload
  end
end
