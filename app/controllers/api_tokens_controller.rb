class ApiTokensController < ApplicationController
  before_action :prevent_caching

  def index
    @api_tokens = Current.user.api_tokens.includes(send_targets: [ :channel, :conversation ]).order(created_at: :desc)
  end

  def new
    @api_token = Current.user.api_tokens.new
    load_sendable_chats
  end

  def create
    @api_token = Current.user.api_tokens.new(api_token_params)

    if @api_token.save
      render :create, status: :created
    else
      load_sendable_chats
      render :new, status: :unprocessable_entity
    end
  end

  def destroy
    Current.user.api_tokens.find(params[:id]).destroy!
    redirect_to api_tokens_path, notice: "Token revoked"
  end

  private

  def api_token_params
    params.require(:api_token).permit(:name, :permission, send_channel_ids: [], send_conversation_ids: [])
  end

  def load_sendable_chats
    @channels = Channel.joins(:server).where(servers: { user_id: Current.user.id }).joined.includes(:server).order(:name)
    @conversations = Conversation.joins(:server).where(servers: { user_id: Current.user.id }).open.includes(:server).order(:target_nick)
  end

  def prevent_caching
    response.headers["Cache-Control"] = "no-store"
  end
end
