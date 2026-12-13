class McpServer::ListChats < McpServer::Tool
  tool_name "list_chats"
  title "List channels and direct messages"
  description "List the user's IRC channels and direct message conversations with unread counts. Use the returned channel_id or direct_message_id with read_messages."
  input_schema(
    properties: {
      server_id: { type: "integer", description: "Only list chats on this server" },
      unread_only: { type: "boolean", description: "Only list chats with unread messages" }
    },
    additionalProperties: false
  )
  annotations(read_only_hint: true, destructive_hint: false, idempotent_hint: true, open_world_hint: false)

  MAX_CHATS = 200

  class << self
    private

    def run(user, api_token, server_id: nil, unread_only: false)
      channels = channels_for(user).order(:name).limit(MAX_CHATS)
      conversations = conversations_for(user).open.order(last_message_at: :desc).limit(MAX_CHATS)

      if server_id
        channels = channels.where(server_id: server_id)
        conversations = conversations.where(server_id: server_id)
      end

      channel_rows = channels.map do |channel|
        chat_json(channel).merge(joined: channel.joined?, topic: channel.topic, unread_count: unread_count(channel), sendable: api_token.can_send_to?(channel))
      end
      dm_rows = conversations.map do |conversation|
        chat_json(conversation).merge(online: conversation.online?, unread_count: unread_count(conversation), sendable: api_token.can_send_to?(conversation))
      end

      if unread_only
        channel_rows.select! { |row| row[:unread_count].positive? }
        dm_rows.select! { |row| row[:unread_count].positive? }
      end

      { channels: channel_rows, direct_messages: dm_rows }
    end
  end
end
