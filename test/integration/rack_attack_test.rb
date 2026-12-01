require "test_helper"

class RackAttackTest < ActionDispatch::IntegrationTest
  ANON_HEADER = "X-Ideabug-Anon-Id".freeze

  setup do
    Rack::Attack.cache.store.clear
    Rack::Attack.enabled = true
  end

  teardown do
    Rack::Attack.cache.store.clear
  end

  test "throttles ticket creation per anon id after 5 requests in 10 minutes" do
    contact = create(:contact, :anonymous, anonymous_id: "ib_throttle_test_anon_42")
    headers = {ANON_HEADER => contact.anonymous_id}
    payload = {ticket: {title: "feature x", classification: "feature_request"}}

    5.times do |i|
      post api_v1_tickets_url, headers: headers, params: payload, as: :json
      assert_response :created, "request #{i + 1}/5 should succeed"
    end

    post api_v1_tickets_url, headers: headers, params: payload, as: :json
    assert_response :too_many_requests
  end

  test "counts agent tickets per submitter, not per the host app's shared IP" do
    payload = {ticket: {title: "Import fails", classification: "bug"}}
    first = create(:contact, external_id: "host-user-1")
    second = create(:contact, external_id: "host-user-2")

    20.times do |i|
      post api_v1_tickets_url, headers: agent_headers(first), params: payload, as: :json
      assert_response :created, "agent request #{i + 1}/20 should succeed"
    end

    post api_v1_tickets_url, headers: agent_headers(first), params: payload, as: :json
    assert_response :too_many_requests

    post api_v1_tickets_url, headers: agent_headers(second), params: payload, as: :json
    assert_response :created, "another submitter from the same IP is not blocked"
  end

  test "still counts identified widget tickets per IP" do
    payload = {ticket: {title: "Idea", classification: "bug"}}

    20.times do |i|
      contact = create(:contact, external_id: "widget-user-#{i}")
      token = JwtTestIssuer.generate_token(contact)
      post api_v1_tickets_url, headers: {"Authorization" => "Bearer #{token}"}, params: payload, as: :json
      assert_response :created
    end

    token = JwtTestIssuer.generate_token(create(:contact, external_id: "widget-user-21"))
    post api_v1_tickets_url, headers: {"Authorization" => "Bearer #{token}"}, params: payload, as: :json
    assert_response :too_many_requests
  end

  private

  def agent_headers(contact)
    {"Authorization" => "Bearer #{JwtTestIssuer.generate_token(contact, src: "agent")}"}
  end
end
