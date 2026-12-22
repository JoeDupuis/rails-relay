require "application_system_test_case"

class LayoutTest < ApplicationSystemTestCase
  setup do
    @user = users(:joe)
    @test_id = SecureRandom.hex(4)
  end

  def create_server_with_channel
    server = @user.servers.create!(
      address: "#{@test_id}-irc.example.chat",
      nickname: "testnick",
      connected_at: Time.current
    )
    Channel.create!(server: server, name: "#test", joined: true)
    server
  end

  test "desktop shows all three columns" do
    create_server_with_channel
    sign_in_as(@user)
    visit root_path

    assert_selector ".app-layout"
    assert_selector ".sidebar"
    assert_selector ".main"
  end

  test "sidebar shows servers and channels" do
    create_server_with_channel
    sign_in_as(@user)
    visit root_path

    assert_selector "[data-qa='server-group']"
    assert_selector "[data-qa='channel-item']"
  end

  test "clicking channel navigates to channel" do
    server = create_server_with_channel
    channel = server.channels.first
    sign_in_as(@user)
    visit root_path

    find("[data-qa='channel-link']", text: "#test").click
    assert_selector ".channel-view .name", text: "#test"
    assert_current_path channel_path(channel)
  end

  test "settings menu links to the servers page" do
    server = create_server_with_channel
    sign_in_as(@user)
    visit channel_path(server.channels.first)

    open_settings_menu
    click_link "Servers"
    assert_current_path root_path
  end

  test "settings menu shows user email" do
    create_server_with_channel
    sign_in_as(@user)
    visit root_path

    open_settings_menu
    assert_selector "[data-qa='user-email']", text: @user.email_address
  end

  test "sign out button works" do
    create_server_with_channel
    sign_in_as(@user)
    visit root_path

    open_settings_menu
    click_button "Sign out"
    assert_current_path new_session_path
  end

  test "desktop has no top bar" do
    create_server_with_channel
    sign_in_as(@user)
    visit root_path

    assert_no_selector ".app-header"
    assert_selector ".sidebar-search"
    assert_selector ".sidebar-footer .nick"
  end

  test "jump to filters chats and opens the first match" do
    server = create_server_with_channel
    Channel.create!(server: server, name: "#other", joined: true)
    sign_in_as(@user)
    visit root_path

    find(".sidebar-search .query").fill_in(with: "oth")
    assert_no_selector "[data-qa='channel-link']", text: "#test"
    assert_selector "[data-qa='channel-link']", text: "#other"

    find(".sidebar-search .query").send_keys(:enter)
    assert_selector ".channel-view .name", text: "#other"
  end

  private

  def open_settings_menu
    find(".sidebar-footer summary").click
  end
end
