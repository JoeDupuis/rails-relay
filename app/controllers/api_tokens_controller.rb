class ApiTokensController < ApplicationController
  before_action :prevent_caching

  def index
    @api_tokens = Current.user.api_tokens.order(created_at: :desc)
  end

  def new
    @api_token = Current.user.api_tokens.new
  end

  def create
    @api_token = Current.user.api_tokens.new(api_token_params)

    if @api_token.save
      render :create, status: :created
    else
      render :new, status: :unprocessable_entity
    end
  end

  def destroy
    Current.user.api_tokens.find(params[:id]).destroy!
    redirect_to api_tokens_path, notice: "Token revoked"
  end

  private

  def api_token_params
    params.require(:api_token).permit(:name, :permission)
  end

  def prevent_caching
    response.headers["Cache-Control"] = "no-store"
  end
end
