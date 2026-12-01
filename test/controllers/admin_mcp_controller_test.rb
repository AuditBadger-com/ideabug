require "test_helper"

class AdminMcpControllerTest < ActionDispatch::IntegrationTest
  TOKEN = "t" * 40

  setup do
    @previous_token = ENV["ADMIN_MCP_TOKEN"]
    ENV["ADMIN_MCP_TOKEN"] = TOKEN
    @acme = create(:contact, info_payload: {"email" => "ana@acme.test"}, segments_payload: {"account" => "acme"})
    @agent_bug = create(:ticket, :bug, source: "agent", contact: @acme, title: "Import fails",
      description: "Evidence import stops", context: {"via" => "mcp"})
  end

  teardown do
    ENV["ADMIN_MCP_TOKEN"] = @previous_token
  end

  context "authentication" do
    should "refuse a request without the token" do
      post "/mcp", params: tools_list, as: :json
      assert_response :unauthorized
    end

    should "refuse a wrong token" do
      post "/mcp", params: tools_list, headers: auth("x" * 40), as: :json
      assert_response :unauthorized
    end

    should "refuse every request when the token setting is too short" do
      ENV["ADMIN_MCP_TOKEN"] = "short"
      post "/mcp", params: tools_list, headers: auth("short"), as: :json
      assert_response :unauthorized
    end

    should "list the three tools with the token" do
      post "/mcp", params: tools_list, headers: auth, as: :json
      assert_response :success
      names = JSON.parse(response.body).dig("result", "tools").pluck("name")
      assert_equal %w[list_tickets get_ticket resolve_ticket], names
    end
  end

  context "list_tickets" do
    should "filter open agent reports by account" do
      create(:ticket, :bug, source: "agent", contact: @acme, status: :completed)
      create(:ticket, :bug, source: "widget", contact: @acme)
      other = create(:contact, segments_payload: {"account" => "globex"})
      create(:ticket, :bug, source: "agent", contact: other)

      result = call_tool("list_tickets", status: "open", source: "agent", account: "acme")

      assert_equal [@agent_bug.id], result["tickets"].pluck("id")
      ticket = result["tickets"].sole
      assert_equal "acme", ticket["account"]
      assert_equal "ana@acme.test", ticket["submitter_email"]
      assert_equal "http://www.example.com/tickets/#{@agent_bug.id}", ticket["admin_url"]
    end

    should "find text and honour the limit" do
      3.times { |n| create(:ticket, title: "Export broken #{n}") }

      result = call_tool("list_tickets", q: "export", limit: 2)

      assert_equal 2, result["tickets"].size
    end
  end

  context "get_ticket" do
    should "return the description and context" do
      result = call_tool("get_ticket", id: @agent_bug.id)

      assert_equal "Evidence import stops", result["description"]
      assert_equal({"via" => "mcp"}, result["context"])
    end

    should "answer not_found as a tool error" do
      body = call_tool_body("get_ticket", id: 0)

      assert body.dig("result", "isError")
      assert_equal "not_found", body.dig("result", "structuredContent", "error")
    end
  end

  context "resolve_ticket" do
    should "complete a ticket with a note and ship it" do
      freeze_time do
        result = call_tool("resolve_ticket", id: @agent_bug.id, status: "completed",
          resolution_note: "Fixed in today's release.")

        assert_equal "completed", result["status"]
        @agent_bug.reload
        assert_equal "Fixed in today's release.", @agent_bug.resolution_note
        assert_equal Time.current, @agent_bug.shipped_at
      end
    end

    should "decline a ticket, keep the note when omitted, and drop it off the schedule" do
      @agent_bug.update!(resolution_note: "Works as designed.", scheduled_for: 1.week.from_now)

      call_tool("resolve_ticket", id: @agent_bug.id, status: "declined")

      @agent_bug.reload
      assert @agent_bug.declined_status?
      assert_equal "Works as designed.", @agent_bug.resolution_note
      assert_nil @agent_bug.scheduled_for
      assert_nil @agent_bug.shipped_at
    end

    should "remove the note when sent empty" do
      @agent_bug.update!(resolution_note: "Old reply")

      call_tool("resolve_ticket", id: @agent_bug.id, status: "in_progress", resolution_note: "")

      assert_nil @agent_bug.reload.resolution_note
    end
  end

  private

  def auth(token = TOKEN)
    {"Authorization" => "Bearer #{token}", "Accept" => "application/json, text/event-stream"}
  end

  def tools_list
    {jsonrpc: "2.0", id: 1, method: "tools/list"}
  end

  def call_tool_body(name, **arguments)
    post "/mcp", params: {jsonrpc: "2.0", id: 1, method: "tools/call", params: {name: name, arguments: arguments}},
      headers: auth, as: :json
    assert_response :success
    JSON.parse(response.body)
  end

  def call_tool(name, **arguments)
    body = call_tool_body(name, **arguments)
    refute body.dig("result", "isError"), body.inspect
    body.dig("result", "structuredContent")
  end
end
