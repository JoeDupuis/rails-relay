class ConnectionHealthCheckJob < ApplicationJob
  queue_as :default

  UNAVAILABLE = { "connections" => [], "connected" => [] }.freeze

  def perform
    return unless Server.exists?

    checked_at = Time.current
    status = fetch_status
    return if status.nil?

    mark_dead_connections_disconnected(status["connections"], checked_at)
    mark_live_connections_connected(status["connected"], checked_at)
    reconnect_dropped_connections(status["connections"]) unless status.equal?(UNAVAILABLE)
  end

  private

  def fetch_status
    response = InternalApiClient.status
    return unless response.is_a?(Net::HTTPSuccess)

    JSON.parse(response.body)
  rescue InternalApiClient::ServiceTimeout
    nil
  rescue InternalApiClient::ServiceUnavailable
    UNAVAILABLE
  end

  def mark_dead_connections_disconnected(active_ids, checked_at)
    Server.where(connected_at: ...checked_at)
      .where.not(id: Array(active_ids))
      .find_each(&:mark_disconnected!)
  end

  def mark_live_connections_connected(connected_ids, checked_at)
    Server.where(id: Array(connected_ids), connected_at: nil, updated_at: ...checked_at).find_each do |server|
      IrcEventHandler.handle(server, { type: "connected" })
    end
  end

  def reconnect_dropped_connections(active_ids)
    Server.where(auto_connect: true).where.not(id: Array(active_ids)).find_each do |server|
      server.start_connection
    rescue InternalApiClient::ServiceUnavailable => e
      Rails.logger.warn "[IRC-#{server.id}] Reconnect failed: #{e.message}"
    end
  end
end
