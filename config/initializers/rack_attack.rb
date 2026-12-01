class Rack::Attack
  ANON_HEADER = "HTTP_X_IDEABUG_ANON_ID".freeze

  AGENT_CLAIMS_ENV = "ideabug.agent_jwt_claims".freeze

  Rack::Attack.cache.store = ActiveSupport::Cache::MemoryStore.new

  # The host app files agent reports from its own servers, so they all share
  # one IP. They are counted per submitter instead. A request counts as an
  # agent request only when its Bearer token verifies and carries
  # src: "agent", which only the host app can sign. Memoized per request.
  def self.agent_jwt_claims(req)
    req.env.fetch(AGENT_CLAIMS_ENV) do
      bearer = req.get_header("HTTP_AUTHORIZATION").to_s[/\ABearer (.+)\z/, 1]
      claims = begin
        bearer && JwtCredentialService.verify_token(bearer)
      rescue
        nil
      end
      req.env[AGENT_CLAIMS_ENV] = (claims if claims&.dig("src") == "agent")
    end
  end

  throttle("api/v1/tickets create per anon", limit: 5, period: 10.minutes) do |req|
    if req.post? && req.path == "/api/v1/tickets"
      req.env[ANON_HEADER].presence
    end
  end

  throttle("api/v1/tickets create per ip", limit: 20, period: 1.hour) do |req|
    if req.post? && req.path == "/api/v1/tickets" && !agent_jwt_claims(req)
      req.ip
    end
  end

  throttle("api/v1/tickets create per agent submitter", limit: 20, period: 1.hour) do |req|
    if req.post? && req.path == "/api/v1/tickets"
      agent_jwt_claims(req)&.dig("id").presence
    end
  end

  throttle("api/v1/tickets vote per anon", limit: 60, period: 1.hour) do |req|
    if req.post? && req.path =~ %r{\A/api/v1/tickets/\d+/vote\z}
      req.env[ANON_HEADER].presence
    end
  end

  throttle("api/v1/announcements read_all per anon", limit: 10, period: 1.hour) do |req|
    if req.post? && req.path == "/api/v1/announcements/read_all"
      req.env[ANON_HEADER].presence
    end
  end

  self.throttled_responder = ->(req) {
    match_data = req.env["rack.attack.match_data"] || {}
    headers = {
      "Content-Type" => "application/json",
      "Retry-After" => match_data[:period].to_s
    }
    [429, headers, [{error: "Rate limit exceeded"}.to_json]]
  }
end
