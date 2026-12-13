class McpRequestSizeLimit
  PATH = "/mcp"
  MAX_BYTES = 256.kilobytes

  def initialize(app)
    @app = app
  end

  def call(env)
    return @app.call(env) unless env["PATH_INFO"] == PATH && env["REQUEST_METHOD"] == "POST"

    length = env["CONTENT_LENGTH"]
    if length.blank? || length.to_i > MAX_BYTES
      [ 413, { "content-type" => "text/plain", "cache-control" => "no-store" }, [ "Request body too large or without Content-Length" ] ]
    else
      @app.call(env)
    end
  end
end

Rails.application.config.middleware.insert_before 0, McpRequestSizeLimit
