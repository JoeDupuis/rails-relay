require "test_helper"

class VersionsControllerTest < ActionDispatch::IntegrationTest
  test "returns the running version to a signed in user" do
    sign_in_as(users(:joe))

    get version_path, as: :json

    assert_response :ok
    assert response.parsed_body["version"].present?
  end

  test "requires a session" do
    get version_path, as: :json

    assert_response :redirect
  end

  test "remembers the browser time zone" do
    user = users(:joe)
    sign_in_as(user)
    cookies[:time_zone] = "America/Vancouver"

    get version_path, as: :json

    assert_equal "America/Vancouver", user.reload.time_zone
  end
end
