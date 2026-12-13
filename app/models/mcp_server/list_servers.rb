class McpServer::ListServers < McpServer::Tool
  tool_name "list_servers"
  title "List IRC servers"
  description "List the user's IRC servers with their nickname and whether they are connected."
  input_schema(properties: {}, additionalProperties: false)
  annotations(read_only_hint: true, destructive_hint: false, idempotent_hint: true, open_world_hint: false)

  class << self
    private

    def run(user, _api_token)
      servers = servers_for(user).order(:address).map do |server|
        { server_id: server.id, address: server.address, nickname: server.nickname, connected: server.connected? }
      end

      { servers: servers }
    end
  end
end
