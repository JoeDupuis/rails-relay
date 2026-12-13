class McpServer::ReadMessages < McpServer::Tool
  tool_name "read_messages"
  title "Read messages"
  description "Read messages from one channel or direct message conversation, oldest first. By default returns the latest messages. Use unread_only to get messages the user has not read yet, before_id to page back, or after_id to page forward. Does not mark anything as read."
  input_schema(
    properties: {
      channel_id: { type: "integer" },
      direct_message_id: { type: "integer" },
      limit: { type: "integer", minimum: 1, maximum: 200, description: "Defaults to 50" },
      before_id: { type: "integer", description: "Only messages older than this message id" },
      after_id: { type: "integer", description: "Only messages newer than this message id" },
      unread_only: { type: "boolean", description: "Only messages after the user's read marker" }
    },
    additionalProperties: false
  )
  annotations(read_only_hint: true, destructive_hint: false, idempotent_hint: true, open_world_hint: false)

  class << self
    private

    def run(user, _api_token, channel_id: nil, direct_message_id: nil, limit: nil, before_id: nil, after_id: nil, unread_only: false)
      chat = find_chat(user, channel_id: channel_id, direct_message_id: direct_message_id)
      limit = clamp_limit(limit, default: 50, max: 200)
      scope = chat.messages.reorder(nil)
      after_id = [ after_id.to_i, chat.last_read_message_id.to_i ].max if unread_only

      if after_id
        scope = scope.where("messages.id > ?", after_id.to_i)
        scope = scope.where("messages.id < ?", before_id.to_i) if before_id
        rows = scope.order(id: :asc).limit(limit + 1).to_a
        has_more = rows.size > limit
        rows = rows.first(limit)
      else
        scope = scope.where("messages.id < ?", before_id.to_i) if before_id
        rows = scope.order(id: :desc).limit(limit + 1).to_a
        has_more = rows.size > limit
        rows = rows.first(limit).reverse
      end

      { chat: chat_json(chat), messages: rows.map { |message| message_json(message) }, has_more: has_more }
    end
  end
end
