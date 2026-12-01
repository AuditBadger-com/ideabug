# The tools of the admin MCP endpoint (POST /mcp): query tickets and resolve
# them with a note for the submitter. Only an admin token reaches them, so they
# see every ticket, private ones included.
#
# Each tool answers with the same payload as JSON text and as structured
# content. The server context carries `base_url`, used for the admin link.
module AdminMcpTools
  LIST_LIMIT_DEFAULT = 25
  LIST_LIMIT_MAX = 100
  RESOLVE_STATUSES = Ticket.statuses.keys.freeze

  module_function

  def all
    [list_tickets, get_ticket, resolve_ticket]
  end

  def list_tickets
    MCP::Tool.define(
      name: "list_tickets",
      description: "List feedback tickets, newest first. Filter by status (or \"open\" for not completed and " \
        "not declined), source (\"agent\" for AI agent reports), classification, account subdomain, text and date.",
      input_schema: {
        type: "object",
        properties: {
          status: {type: "string", enum: [TicketSearch::OPEN_STATUS, *Ticket.statuses.keys]},
          source: {type: "string", enum: Ticket::SOURCES},
          classification: {type: "string", enum: Ticket.classifications.keys},
          account: {type: "string", description: "The host app account subdomain of the submitter."},
          q: {type: "string", description: "Text to find in the title or description."},
          created_after: {type: "string", description: "ISO 8601 date or time."},
          limit: {type: "integer", minimum: 1, maximum: LIST_LIMIT_MAX}
        },
        additionalProperties: false
      },
      annotations: {read_only_hint: true, destructive_hint: false, idempotent_hint: true, open_world_hint: false}
    ) do |server_context:, **input|
      limit = input.fetch(:limit, LIST_LIMIT_DEFAULT).to_i.clamp(1, LIST_LIMIT_MAX)
      filters = input.slice(:status, :source, :classification, :account, :q, :created_after)
      tickets = TicketSearch.new(**filters).scope.limit(limit).to_a

      AdminMcpTools.respond(
        {tickets: tickets.map { |ticket| AdminMcpTools.summary(ticket, server_context[:base_url]) }}
      )
    end
  end

  def get_ticket
    MCP::Tool.define(
      name: "get_ticket",
      description: "Read one ticket: full description, submission context, submitter and resolution note.",
      input_schema: {
        type: "object",
        properties: {id: {type: "integer"}},
        required: %w[id],
        additionalProperties: false
      },
      annotations: {read_only_hint: true, destructive_hint: false, idempotent_hint: true, open_world_hint: false}
    ) do |server_context:, id:|
      ticket = Ticket.includes(:contact).find_by(id: id)
      next AdminMcpTools.not_found(id) unless ticket

      AdminMcpTools.respond(AdminMcpTools.details(ticket, server_context[:base_url]))
    end
  end

  def resolve_ticket
    MCP::Tool.define(
      name: "resolve_ticket",
      description: "Set a ticket's status. completed marks it shipped; declined takes it off the roadmap " \
        "schedule. resolution_note is a short reply only the submitter sees in the widget; omit it to keep " \
        "the current note, send an empty string to remove it.",
      input_schema: {
        type: "object",
        properties: {
          id: {type: "integer"},
          status: {type: "string", enum: RESOLVE_STATUSES},
          resolution_note: {type: "string", maxLength: Ticket::RESOLUTION_NOTE_LENGTH}
        },
        required: %w[id status],
        additionalProperties: false
      },
      annotations: {read_only_hint: false, destructive_hint: false, idempotent_hint: true, open_world_hint: false}
    ) do |server_context:, id:, status:, **input|
      ticket = Ticket.includes(:contact).find_by(id: id)
      next AdminMcpTools.not_found(id) unless ticket

      note = input.key?(:resolution_note) ? input[:resolution_note] : ticket.resolution_note
      ticket.resolve!(status: status, resolution_note: note)

      AdminMcpTools.respond(AdminMcpTools.details(ticket, server_context[:base_url]))
    rescue ActiveRecord::RecordInvalid => error
      AdminMcpTools.respond({error: "invalid", detail: error.record.errors.full_messages.to_sentence}, error: true)
    end
  end

  def summary(ticket, base_url)
    contact_info = ticket.contact&.info_payload || {}
    {
      id: ticket.id,
      title: ticket.title,
      status: ticket.status,
      classification: ticket.classification,
      source: ticket.source,
      account: ticket.contact&.segments_payload&.dig("account"),
      submitter_email: contact_info["email"],
      created_at: ticket.created_at.iso8601,
      resolution_note: ticket.resolution_note,
      admin_url: "#{base_url}/tickets/#{ticket.id}"
    }
  end

  def details(ticket, base_url)
    summary(ticket, base_url).merge(
      description: ticket.description,
      context: ticket.context,
      public_on_roadmap: ticket.public_on_roadmap,
      votes_count: ticket.votes_count,
      shipped_at: ticket.shipped_at&.iso8601
    )
  end

  def not_found(id)
    respond({error: "not_found", detail: "No ticket with id #{id}."}, error: true)
  end

  def respond(payload, error: false)
    MCP::Tool::Response.new([{type: "text", text: JSON.generate(payload)}], error: error, structured_content: payload)
  end
end
