class McpController < ActionController::API
  MAX_BODY_BYTES = McpRequestSizeLimit::MAX_BYTES

  wrap_parameters false

  before_action :prevent_caching
  before_action :reject_foreign_origin
  rate_limit to: 300, within: 1.minute, name: "mcp-ip", with: -> { head :too_many_requests }
  before_action :authenticate_api_token
  rate_limit to: 120, within: 1.minute, name: "mcp-token", by: -> { @api_token.id }, with: -> { head :too_many_requests }, only: :create

  def show
    method_not_allowed
  end

  def create
    return head(:unsupported_media_type) unless request.media_type == "application/json"
    return head(:content_too_large) if request.content_length.to_i > MAX_BODY_BYTES

    body = request.raw_post
    return head(:content_too_large) if body.bytesize > MAX_BODY_BYTES
    return render(json: batch_not_supported, status: :bad_request) if body.lstrip.start_with?("[")

    response_json = McpServer.new(api_token: @api_token).handle_json(body)

    if response_json.nil?
      head :accepted
    else
      render json: response_json
    end
  end

  def destroy
    method_not_allowed
  end

  private

  def authenticate_api_token
    scheme, token = request.authorization.to_s.split(" ", 2)
    @api_token = ApiToken.authenticate(token.to_s.strip) if scheme&.casecmp?("Bearer")

    return if @api_token

    response.headers["WWW-Authenticate"] = 'Bearer realm="rails-relay", error="invalid_token"'
    head :unauthorized
  end

  def reject_foreign_origin
    origin = request.headers["Origin"]
    return if origin.blank? || origin == request.base_url

    head :forbidden
  end

  def batch_not_supported
    { jsonrpc: "2.0", id: nil, error: { code: -32600, message: "Batch requests are not supported" } }
  end

  def method_not_allowed
    response.headers["Allow"] = "POST"
    head :method_not_allowed
  end

  def prevent_caching
    response.headers["Cache-Control"] = "no-store"
  end
end
