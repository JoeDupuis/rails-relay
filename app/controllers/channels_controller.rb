class ChannelsController < ApplicationController
  before_action :set_server, only: [ :create ]
  before_action :set_channel, only: [ :show, :destroy, :update ]

  def show
    @last_read_message_id = @channel.last_read_message_id
    @channel.mark_as_read!
    @messages = @channel.messages.includes(server: :user).order(created_at: :desc, id: :desc).limit(50).reverse
    @has_more = @messages.size == 50
    @oldest_id = @messages.first&.id
  end

  def create
    @channel = @server.channels.find_or_initialize_by(name: normalize_channel_name(channel_params[:name]))

    InternalApiClient.send_command(
      server_id: @server.id,
      command: "join",
      params: { channel: @channel.name }
    )

    @channel.save! unless @channel.persisted?
    redirect_to @channel
  rescue InternalApiClient::ServiceUnavailable
    redirect_to @server, alert: "IRC service unavailable"
  rescue InternalApiClient::ConnectionNotFound
    redirect_to @server, alert: "Server not connected"
  end

  def update
    @channel.update!(channel_params)
    redirect_to @channel
  end

  def destroy
    InternalApiClient.send_command(
      server_id: @channel.server_id,
      command: "part",
      params: { channel: @channel.name }
    )

    @channel.update!(joined: false)
    redirect_to @channel.server
  rescue InternalApiClient::ServiceUnavailable
    redirect_to @channel, alert: "IRC service unavailable"
  rescue InternalApiClient::ConnectionNotFound
    redirect_to @channel.server, alert: "Server not connected"
  end

  private

  def set_server
    @server = Current.user.servers.find(params[:server_id])
  end

  def set_channel
    @channel = Channel.joins(:server).where(servers: { user_id: Current.user.id }).find(params[:id])
  end

  def channel_params
    params.require(:channel).permit(:name, :auto_join)
  end

  def normalize_channel_name(name)
    name = name.strip
    name.start_with?("#", "&") ? name : "##{name}"
  end
end
