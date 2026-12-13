class McpRequestSizeLimit
  PATH = "/mcp"
  MAX_BYTES = 256.kilobytes

  def initialize(app)
    @app = app
  end

  def call(env)
    return @app.call(env) unless mcp_path?(env["PATH_INFO"])

    length = env["CONTENT_LENGTH"]
    if length.to_i > MAX_BYTES || (length.blank? && env["REQUEST_METHOD"] == "POST")
      [ 413, { "content-type" => "text/plain", "cache-control" => "no-store" }, [ "Request body too large or without Content-Length" ] ]
    else
      @app.call(env)
    end
  end

  private

  def mcp_path?(path)
    path.to_s.squeeze("/").chomp("/").sub(/\.[^\/]*\z/, "").casecmp?(PATH)
  end
end

Rails.application.config.middleware.insert_before 0, McpRequestSizeLimit
