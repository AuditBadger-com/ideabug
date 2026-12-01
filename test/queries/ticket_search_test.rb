require "test_helper"

class TicketSearchTest < ActiveSupport::TestCase
  should "treat open as neither completed nor declined" do
    open_ticket = create(:ticket, status: :in_progress)
    create(:ticket, status: :completed)
    create(:ticket, status: :declined)

    assert_equal [open_ticket], TicketSearch.new(status: "open").scope.to_a
  end

  should "ignore unknown filter values" do
    tickets = create_list(:ticket, 2)

    found = TicketSearch.new(status: "bogus", source: "bogus", classification: "bogus", created_after: "not a date").scope

    assert_equal tickets.map(&:id).sort, found.map(&:id).sort
  end

  should "escape LIKE wildcards in the text filter" do
    create(:ticket, title: "100% broken")
    create(:ticket, title: "1000 tickets")

    assert_equal ["100% broken"], TicketSearch.new(q: "100%").scope.map(&:title)
  end

  should "filter by created_after" do
    create(:ticket, created_at: 3.days.ago)
    recent = create(:ticket, created_at: 1.hour.ago)

    assert_equal [recent], TicketSearch.new(created_after: 1.day.ago.iso8601).scope.to_a
  end
end
