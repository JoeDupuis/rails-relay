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
end
