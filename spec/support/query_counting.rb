# frozen_string_literal: true

# Counts the SQL a block actually issues, for N+1 guards.
#
# The useful assertion is almost never an absolute number — that churns every
# time a query is added or removed for an unrelated reason. It is that the count
# **does not grow** when the data does: same page, more rows, same queries.
module QueryCounting
  IGNORED_QUERY_NAMES = %w[SCHEMA TRANSACTION].freeze

  def queries_issued
    queries = []

    subscriber = ActiveSupport::Notifications.subscribe("sql.active_record") do |*, payload|
      next if IGNORED_QUERY_NAMES.include?(payload[:name].to_s)
      next if payload[:cached]

      queries << payload[:sql]
    end

    yield
    queries
  ensure
    ActiveSupport::Notifications.unsubscribe(subscriber)
  end
end

RSpec.configure do |config|
  config.include QueryCounting
end
