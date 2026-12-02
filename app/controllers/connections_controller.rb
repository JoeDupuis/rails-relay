class ConnectionsController < ApplicationController
  before_action :set_server

  def create
    @server.connect!
    redirect_back fallback_location: @server, notice: "Connecting..."
  rescue InternalApiClient::ServiceUnavailable
    redirect_back fallback_location: @server, alert: "IRC service unavailable"
  end

  def destroy
    @server.disconnect!
    redirect_back fallback_location: @server
  rescue InternalApiClient::ServiceUnavailable
    redirect_back fallback_location: @server, alert: "IRC service unavailable"
  end

  private

  def set_server
    @server = Current.user.servers.find(params[:server_id])
  end
end
