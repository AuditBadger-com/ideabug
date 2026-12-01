# Filters tickets for the admin list and the admin MCP `list_tickets` tool.
# Unknown or blank filter values are ignored, so a filter can never widen the
# result beyond "all tickets".
#
# status accepts a ticket status or "open" (not completed and not declined).
# account matches the `account` segment the host app signs into the JWT.
class TicketSearch
  OPEN_STATUS = "open"

  def initialize(classification: nil, status: nil, source: nil, account: nil, q: nil, created_after: nil, sort: nil)
    @classification = classification.to_s
    @status = status.to_s
    @source = source.to_s
    @account = account.to_s.strip
    @q = q.to_s.strip
    @created_after = created_after
    @sort = sort.to_s
  end

  def scope
    scope = Ticket.includes(:contact)
    scope = scope.where(classification: classification) if Ticket.classifications.key?(classification)
    scope = filter_status(scope)
    scope = scope.where(source: source) if Ticket::SOURCES.include?(source)
    scope = filter_account(scope)
    scope = filter_text(scope)
    scope = scope.where(created_at: created_after_time..) if created_after_time
    (sort == "votes") ? scope.order(votes_count: :desc, created_at: :desc) : scope.order(created_at: :desc)
  end

  private

  attr_reader :classification, :status, :source, :account, :q, :created_after, :sort

  def filter_status(scope)
    if status == OPEN_STATUS
      scope.where.not(status: Ticket::RESOLVED_STATUSES)
    elsif Ticket.statuses.key?(status)
      scope.where(status: status)
    else
      scope
    end
  end

  def filter_account(scope)
    return scope if account.blank?

    scope.joins(:contact).where("contacts.segments_payload ->> 'account' = ?", account)
  end

  def filter_text(scope)
    return scope if q.blank?

    like = "%#{Ticket.sanitize_sql_like(q)}%"
    scope.where("tickets.title ILIKE ? OR tickets.description ILIKE ?", like, like)
  end

  def created_after_time
    return @created_after_time if defined?(@created_after_time)

    @created_after_time = created_after.presence && Time.zone.parse(created_after.to_s)
  rescue ArgumentError
    @created_after_time = nil
  end
end
