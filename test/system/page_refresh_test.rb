require "application_system_test_case"

class PageRefreshTest < ApplicationSystemTestCase
  setup do
    @user = users(:joe)
    @test_id = SecureRandom.hex(4)
  end

  test "refresh is not cancelled by the echo of the page's own request" do
    server = @user.servers.create!(
      address: "#{@test_id}-refresh.example.chat",
      nickname: "oldnick"
    )

    sign_in_as(@user)
    visit server_path(server)

    assert_selector ".nickname strong", text: "oldnick"

    server.update!(nickname: "newnick")
    page.execute_script(<<~JS)
      Turbo.session.recentRequests.add("own-request")
      Turbo.renderStreamMessage(`
        <turbo-stream action="refresh"></turbo-stream>
        <turbo-stream action="refresh" request-id="own-request"></turbo-stream>
      `)
    JS

    assert_selector ".nickname strong", text: "newnick", wait: 5
  end
end
