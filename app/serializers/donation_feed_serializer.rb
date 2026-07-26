# frozen_string_literal: true

# The "Recent donations" feed, one page at a time — the read side of the
# "Show more" button.
#
# The scope is `publicly_visible`, so only **paid** donations are ever in it
# (D-03, D-08): a pending charge and a failed one are both invisible, and a
# 36-month plan contributes one card per month that has actually been paid, not
# 36 today.
#
# **The ordering lives on the scope, not here.** `Donation.publicly_visible` is
# `paid.order(created_at: :desc, id: :desc)`, and that second term is what makes
# OFFSET pagination safe: `created_at` alone is not unique — a recurring plan
# writes all N installments in one transaction, and MySQL's `datetime(6)` will
# happily give two of them the same microsecond — so without the id tie-break
# two rows could swap places between the page 1 and page 2 queries and one of
# them would be served twice while the other was skipped. With it the ordering is
# total, because id is unique.
#
# What that does *not* promise: a donation reaching `paid` **between** the two
# requests still shifts the window by one, which is inherent to offset
# pagination. For a recent-donations feed that is the right trade — the
# alternative is a cursor, and the page needs a total count anyway.
#
# Pagination is hand-rolled rather than pulled from a gem: it is two integers and
# a `LIMIT`, and that total count is needed for "Show more" regardless.
class DonationFeedSerializer
  attr_reader :campaign, :locale, :page, :per_page

  def initialize(campaign, locale:, page: 1, per_page: 10)
    @campaign = campaign
    @locale = locale
    @page = page
    @per_page = per_page
  end

  def to_h
    {
      items: items.map { |donation| DonationSerializer.new(donation, locale: locale).to_h },
      page: page,
      perPage: per_page,
      totalCount: total_count,
      totalPages: total_pages,
      # nil rather than an out-of-range number, so "Show more" is a question the
      # front end asks of the payload rather than one it has to work out.
      nextPage: (page + 1 if page < total_pages)
    }
  end

  private

  def scope = campaign.donations.publicly_visible

  def items
    @items ||= scope.offset((page - 1) * per_page).limit(per_page).to_a
  end

  def total_count
    @total_count ||= scope.count
  end

  # Integer ceiling division — no Float anywhere, per the house rule.
  def total_pages
    return 0 if total_count.zero?

    (total_count + per_page - 1) / per_page
  end
end
