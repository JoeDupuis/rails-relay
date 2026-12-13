class McpServer::SearchMessages < McpServer::Tool
  tool_name "search_messages"
  title "Search messages"
  description "Search the user's IRC history for messages containing some text, newest first. Optionally filter by server, channel, direct message conversation or sender nickname."
  input_schema(
    properties: {
      query: { type: "string", minLength: 2, maxLength: 200 },
      server_id: { type: "integer" },
      channel_id: { type: "integer" },
      direct_message_id: { type: "integer" },
      sender: { type: "string", maxLength: 100, description: "Exact nickname, case insensitive" },
      limit: { type: "integer", minimum: 1, maximum: 100, description: "Defaults to 25" }
    },
    required: [ "query" ],
    additionalProperties: false
  )
  annotations(read_only_hint: true, destructive_hint: false, idempotent_hint: true, open_world_hint: false)

  class << self
    private

    def run(user, _api_token, query:, server_id: nil, channel_id: nil, direct_message_id: nil, sender: nil, limit: nil)
      query = query.to_s.strip
      refuse! "query must be 2 to 200 characters" unless query.length.between?(2, 200)

      scope = Message.where(server_id: servers_for(user).select(:id))
      scope = scope.where(server_id: server_id) if server_id
      scope = scope.where(channel_id: channels_for(user).find(channel_id).id) if channel_id
      if direct_message_id
        conversation = conversations_for(user).find(direct_message_id)
        scope = scope.where(server_id: conversation.server_id, channel_id: nil, target: conversation.target_nick)
      end
      scope = scope.where("LOWER(messages.sender) = ?", sender.to_s.downcase) if sender.present?
      scope = scope.where("messages.content LIKE ? ESCAPE '\\'", "%#{Message.sanitize_sql_like(query)}%")

      rows = scope.includes(:channel).order(id: :desc).limit(clamp_limit(limit, default: 25, max: 100))

      { messages: rows.map { |message| message_json(message).merge(chat: location_json(message)) } }
    end

    def location_json(message)
      if message.channel
        { type: "channel", channel_id: message.channel_id, name: message.channel.name }
      elsif message.target.present?
        { type: "direct_message", server_id: message.server_id, nick: message.target }
      else
        { type: "server", server_id: message.server_id }
      end
    end
  end
end
