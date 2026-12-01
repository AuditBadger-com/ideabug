# Admin MCP endpoint (Streamable HTTP, stateless JSON). It lets the team query
# and resolve tickets from an MCP client such as Claude Code.
#
# One shared bearer token, ADMIN_MCP_TOKEN, protects it. Without that setting
# (or with a token shorter than MIN_TOKEN_LENGTH) every request is refused.
class AdminMcpController < ActionController::API
  SERVER_NAME = "ideabug-admin"
  SERVER_VERSION = "1.0.0"
  MIN_TOKEN_LENGTH = 32

  before_action :authenticate_admin_token!

  def handle
    status, headers, body = transport.handle_request(request)
    headers.each { |key, value| response.set_header(key, value) }
    payload = body&.first

    if payload.present?
      render json: payload, status: status
    else
      head status
    end
  end

  private

  def authenticate_admin_token!
    expected = ENV["ADMIN_MCP_TOKEN"].to_s
    given = request.authorization.to_s.delete_prefix("Bearer ")

    unless expected.length >= MIN_TOKEN_LENGTH && ActiveSupport::SecurityUtils.secure_compare(given, expected)
      head :unauthorized
    end
  end

  def transport
    MCP::Server::Transports::StreamableHTTPTransport.new(
      MCP::Server.new(
        name: SERVER_NAME,
        version: SERVER_VERSION,
        tools: AdminMcpTools.all,
        server_context: {base_url: request.base_url}
      ),
      stateless: true,
      enable_json_response: true,
      # Authentication is Bearer-only, so a DNS rebinding attack has no
      # ambient credentials to use, and the host is the deployed domain.
      dns_rebinding_protection: false,
      # The response is buffered into JSON, so an open SSE stream cannot be served.
      serve_subscriptions_listen: false
    )
  end
end
