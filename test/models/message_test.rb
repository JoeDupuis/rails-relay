require "test_helper"
require "webmock/minitest"

class MessageTest < ActiveSupport::TestCase
  setup do
    @user = users(:joe)
  end

  test "validates sender presence" do
    server = @user.servers.create!(address: "irc.example.com", nickname: "testnick")
    channel = Channel.create!(server: server, name: "#ruby")
    message = Message.new(server: server, channel: channel, sender: "", message_type: "privmsg")
    assert_not message.valid?
    assert_includes message.errors[:sender], "can't be blank"
  end

  test "validates message_type presence" do
    server = @user.servers.create!(address: "irc.example.com", nickname: "testnick")
    channel = Channel.create!(server: server, name: "#ruby")
    message = Message.new(server: server, channel: channel, sender: "nick", message_type: "")
    assert_not message.valid?
    assert_includes message.errors[:message_type], "can't be blank"
  end

  test "belongs to server" do
    server = @user.servers.create!(address: "irc.example.com", nickname: "testnick")
    message = Message.create!(server: server, sender: "nick", message_type: "quit")
    assert_equal server, message.server
  end

  test "belongs to channel optionally" do
    server = @user.servers.create!(address: "irc.example.com", nickname: "testnick")
    message = Message.new(server: server, channel: nil, sender: "nick", message_type: "quit")
    assert message.valid?
  end

  test "has_one notification with dependent destroy" do
    server = @user.servers.create!(address: "irc.example.com", nickname: "testnick")
    message = Message.create!(server: server, sender: "nick", target: "user", message_type: "privmsg", content: "hi")
    Notification.create!(message: message, reason: "dm")

    assert_difference "Notification.count", -1 do
      message.destroy
    end
  end

  test "channel message broadcasts to channel stream" do
    server = @user.servers.create!(address: "irc.example.com", nickname: "testnick")
    channel = Channel.create!(server: server, name: "#ruby")

    message = Message.create!(server: server, channel: channel, sender: "nick", content: "Hello", message_type: "privmsg")
    assert message.persisted?
    assert_equal channel, message.channel
  end

  test "PM message has target set" do
    server = @user.servers.create!(address: "irc.example.com", nickname: "testnick")

    message = Message.create!(server: server, sender: "nick", target: "otheruser", content: "Hello", message_type: "privmsg")
    assert message.persisted?
    assert_equal "otheruser", message.target
    assert_nil message.channel
  end

  test "server message has no channel or target" do
    server = @user.servers.create!(address: "irc.example.com", nickname: "testnick")

    message = Message.create!(server: server, sender: "nick", content: "nick changed", message_type: "nick")
    assert message.persisted?
    assert_nil message.channel
    assert_nil message.target
  end

  test "from_me? returns true when sender matches nickname" do
    server = @user.servers.create!(address: "irc.example.com", nickname: "testnick")
    message = Message.create!(server: server, sender: "testnick", content: "hello", message_type: "privmsg")

    assert message.from_me?("testnick")
  end

  test "from_me? returns true case-insensitively" do
    server = @user.servers.create!(address: "irc.example.com", nickname: "testnick")
    message = Message.create!(server: server, sender: "TestNick", content: "hello", message_type: "privmsg")

    assert message.from_me?("testnick")
    assert message.from_me?("TESTNICK")
    assert message.from_me?("TestNick")
  end

  test "from_me? returns false when sender is different" do
    server = @user.servers.create!(address: "irc.example.com", nickname: "testnick")
    message = Message.create!(server: server, sender: "othernick", content: "hello", message_type: "privmsg")

    assert_not message.from_me?("testnick")
  end

  test "from_me? returns false when nickname is blank" do
    server = @user.servers.create!(address: "irc.example.com", nickname: "testnick")
    message = Message.create!(server: server, sender: "nick", content: "hello", message_type: "privmsg")

    assert_not message.from_me?(nil)
    assert_not message.from_me?("")
  end

  test "highlight? returns true when nickname mentioned in privmsg" do
    server = @user.servers.create!(address: "irc.example.com", nickname: "testnick")
    message = Message.create!(server: server, sender: "alice", content: "Hey testnick, how are you?", message_type: "privmsg")

    assert message.highlight?("testnick")
  end

  test "highlight? returns true when nickname mentioned in action" do
    server = @user.servers.create!(address: "irc.example.com", nickname: "testnick")
    message = Message.create!(server: server, sender: "alice", content: "waves at testnick", message_type: "action")

    assert message.highlight?("testnick")
  end

  test "highlight? returns false for own messages" do
    server = @user.servers.create!(address: "irc.example.com", nickname: "testnick")
    message = Message.create!(server: server, sender: "testnick", content: "Mentioning testnick", message_type: "privmsg")

    assert_not message.highlight?("testnick")
  end

  test "highlight? returns false for non-privmsg/action types" do
    server = @user.servers.create!(address: "irc.example.com", nickname: "testnick")
    message = Message.create!(server: server, sender: "alice", content: "testnick", message_type: "join")

    assert_not message.highlight?("testnick")
  end

  test "highlight? returns false when nickname not mentioned" do
    server = @user.servers.create!(address: "irc.example.com", nickname: "testnick")
    message = Message.create!(server: server, sender: "alice", content: "Hello everyone!", message_type: "privmsg")

    assert_not message.highlight?("testnick")
  end

  test "highlight? uses word boundary matching" do
    server = @user.servers.create!(address: "irc.example.com", nickname: "joe")
    message = Message.create!(server: server, sender: "alice", content: "joey is here", message_type: "privmsg")

    assert_not message.highlight?("joe")
  end

  test "highlight? is case insensitive" do
    server = @user.servers.create!(address: "irc.example.com", nickname: "testnick")
    message = Message.create!(server: server, sender: "alice", content: "Hey TESTNICK!", message_type: "privmsg")

    assert message.highlight?("testnick")
    assert message.highlight?("TESTNICK")
    assert message.highlight?("TestNick")
  end

  test "highlight? returns false when nickname is blank" do
    server = @user.servers.create!(address: "irc.example.com", nickname: "testnick")
    message = Message.create!(server: server, sender: "alice", content: "Hello", message_type: "privmsg")

    assert_not message.highlight?(nil)
    assert_not message.highlight?("")
  end

  test "highlight? returns false when content is blank" do
    server = @user.servers.create!(address: "irc.example.com", nickname: "testnick")
    message = Message.create!(server: server, sender: "alice", content: nil, message_type: "privmsg")

    assert_not message.highlight?("testnick")
  end

  test "broadcast_sidebar_update uses sidebar stream name" do
    server = @user.servers.create!(address: "irc.example.com", nickname: "testnick")
    channel = Channel.create!(server: server, name: "#ruby")

    Current.user_id = @user.id

    assert_turbo_stream_broadcasts "sidebar_#{@user.id}" do
      Message.create!(server: server, channel: channel, sender: "alice", content: "Hello", message_type: "privmsg")
    end
  ensure
    Current.user_id = nil
  end

  test "message with valid file attachment is saved" do
    server = @user.servers.create!(address: "irc.example.com", nickname: "testnick")
    channel = Channel.create!(server: server, name: "#ruby")

    stub_request(:post, "#{Rails.configuration.irc_service_url}/internal/irc/commands").to_return(status: 202, body: { parts: [] }.to_json)

    message = Message.new(server: server, channel: channel, sender: "testnick", message_type: "privmsg")
    message.file.attach(io: File.open(file_fixture("test.png")), filename: "test.png", content_type: "image/png")

    assert message.valid?
    assert message.save
    assert message.file.attached?
  end

  test "message accepts any file type" do
    server = @user.servers.create!(address: "irc.example.com", nickname: "testnick")
    channel = Channel.create!(server: server, name: "#ruby")

    message = Message.new(server: server, channel: channel, sender: "testnick", message_type: "privmsg")
    message.file.attach(io: File.open(file_fixture("test.zip")), filename: "test.zip", content_type: "application/zip")

    assert message.valid?
  end

  test "file_kind classifies attachments by content type" do
    server = @user.servers.create!(address: "irc.example.com", nickname: "testnick")
    channel = Channel.create!(server: server, name: "#ruby")

    kinds = {
      [ "test.png", "image/png" ] => :image,
      [ "test.mp4", "video/mp4" ] => :video,
      [ "test.pdf", "application/pdf" ] => :pdf,
      [ "test.zip", "application/zip" ] => :download
    }

    kinds.each do |(filename, content_type), kind|
      message = Message.new(server: server, channel: channel, sender: "testnick", message_type: "privmsg")
      message.file.attach(io: File.open(file_fixture(filename)), filename: filename, content_type: content_type)
      assert_equal kind, message.file_kind, filename
    end

    message = Message.new(server: server, channel: channel, sender: "testnick", message_type: "privmsg")
    message.file.attach(io: StringIO.new("ID3"), filename: "song.mp3", content_type: "audio/mpeg")
    assert_equal :audio, message.file_kind

    assert_nil Message.new.file_kind
  end

  test "message with file too large has error" do
    server = @user.servers.create!(address: "irc.example.com", nickname: "testnick")
    channel = Channel.create!(server: server, name: "#ruby")

    message = Message.new(server: server, channel: channel, sender: "testnick", message_type: "privmsg")
    large_file = StringIO.new("x" * 101.megabytes)
    message.file.attach(io: large_file, filename: "large.mp4", content_type: "video/mp4")

    assert_not message.valid?
    assert_includes message.errors[:file], "must be less than 100MB"
  end

  test "file upload generates URL in content" do
    server = @user.servers.create!(address: "irc.example.com", nickname: "testnick")
    channel = Channel.create!(server: server, name: "#ruby")

    stub_request(:post, "#{Rails.configuration.irc_service_url}/internal/irc/commands").to_return(status: 202, body: { parts: [] }.to_json)

    message = Message.new(server: server, channel: channel, sender: "testnick", message_type: "privmsg")
    message.file.attach(io: File.open(file_fixture("test.png")), filename: "test.png", content_type: "image/png")
    message.save!

    assert message.content.present?
    assert_match %r{/rails/active_storage/blobs/}, message.content
  end

  test "file upload sends IRC command" do
    server = @user.servers.create!(address: "irc.example.com", nickname: "testnick")
    channel = Channel.create!(server: server, name: "#ruby")

    stub = stub_request(:post, "#{Rails.configuration.irc_service_url}/internal/irc/commands")
             .with(body: hash_including("command" => "privmsg", "params" => hash_including("target" => "#ruby")))
             .to_return(status: 202, body: { parts: [] }.to_json)

    message = Message.new(server: server, channel: channel, sender: "testnick", message_type: "privmsg")
    message.file.attach(io: File.open(file_fixture("test.png")), filename: "test.png", content_type: "image/png")
    message.save!

    assert_requested(stub)
  end

  test "continues a message from the same sender within five minutes" do
    server = @user.servers.create!(address: "irc.example.com", nickname: "testnick")
    channel = Channel.create!(server: server, name: "#ruby")
    first = Message.create!(server: server, channel: channel, sender: "alice", message_type: "privmsg", content: "one", created_at: 3.minutes.ago)
    second = Message.new(server: server, channel: channel, sender: "Alice", message_type: "privmsg", content: "two", created_at: Time.current)

    assert second.continues?(first)
  end

  test "starts a new group after a pause, another sender or a non chat message" do
    server = @user.servers.create!(address: "irc.example.com", nickname: "testnick")
    channel = Channel.create!(server: server, name: "#ruby")
    first = Message.create!(server: server, channel: channel, sender: "alice", message_type: "privmsg", content: "one", created_at: 10.minutes.ago)

    assert_not Message.new(sender: "alice", message_type: "privmsg", created_at: Time.current).continues?(first)
    assert_not Message.new(sender: "bob", message_type: "privmsg", created_at: first.created_at + 1.minute).continues?(first)
    assert_not Message.new(sender: "alice", message_type: "action", created_at: first.created_at + 1.minute).continues?(first)
    assert_not Message.new(sender: "alice", message_type: "privmsg").continues?(nil)
  end

  test "reads a bouncer playback timestamp out of the content" do
    message = Message.new(sender: "alice", message_type: "privmsg", content: "[21:02:59] hello there", created_at: Time.utc(2026, 12, 22, 22, 0))

    assert_equal Time.utc(2026, 12, 22, 21, 2, 59), message.playback_time
    assert_equal "hello there", message.display_content
  end

  test "leaves content without a playback timestamp alone" do
    message = Message.new(sender: "alice", message_type: "privmsg", content: "[note] hello")

    assert_nil message.playback_time
    assert_equal "[note] hello", message.display_content
  end

  test "local time and day boundaries follow the user's time zone" do
    @user.update!(time_zone: "America/Vancouver")
    server = @user.servers.create!(address: "irc.example.com", nickname: "testnick")
    channel = Channel.create!(server: server, name: "#ruby")
    late = Message.create!(server: server, channel: channel, sender: "alice", message_type: "privmsg", content: "late", created_at: Time.utc(2026, 12, 23, 6, 0))
    later = Message.create!(server: server, channel: channel, sender: "alice", message_type: "privmsg", content: "later", created_at: Time.utc(2026, 12, 23, 8, 30))

    assert_equal 22, late.local_time.day
    assert_equal 23, later.local_time.day
    assert later.starts_new_day?(late)
    assert_not later.continues?(late)
  end

  test "bouncer status lines are system lines" do
    assert Message.new(sender: "***", message_type: "privmsg").system?
    assert Message.new(sender: "alice", message_type: "join").system?
    assert_not Message.new(sender: "alice", message_type: "privmsg").system?
  end

  test "channel counts unread mentions of the user's nick" do
    server = @user.servers.create!(address: "irc.example.com", nickname: "nightowl")
    channel = Channel.create!(server: server, name: "#help", joined: true)
    read = Message.create!(server: server, channel: channel, sender: "kenji_", message_type: "privmsg", content: "hi")
    channel.update!(last_read_message_id: read.id)
    Message.create!(server: server, channel: channel, sender: "kenji_", message_type: "privmsg", content: "NightOwl can you help?")
    Message.create!(server: server, channel: channel, sender: "kenji_", message_type: "privmsg", content: "anyone?")

    assert_equal 1, channel.unread_mentions_count
    assert_equal 2, channel.unread_count
  end

  test "bouncer stamps are UTC and shown in the user's time zone" do
    @user.update!(time_zone: "America/Vancouver")
    server = @user.servers.create!(address: "irc.example.com", nickname: "testnick")
    channel = Channel.create!(server: server, name: "#ruby")
    replayed = Message.create!(server: server, channel: channel, sender: "alice", message_type: "privmsg", content: "[15:04:00] hi", created_at: Time.utc(2026, 12, 22, 21, 30))
    overnight = Message.create!(server: server, channel: channel, sender: "alice", message_type: "privmsg", content: "[23:50:00] late", created_at: Time.utc(2026, 12, 23, 0, 5))

    assert_equal Time.utc(2026, 12, 22, 15, 4), replayed.local_time
    assert_equal "America/Vancouver", replayed.local_time.time_zone.name
    assert_equal Time.utc(2026, 12, 22, 23, 50), overnight.local_time
  end
end
