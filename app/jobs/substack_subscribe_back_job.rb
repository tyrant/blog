# frozen_string_literal: true

# Hourly, and when switched on at /admin/subscription-cleanup. Does nothing while off.
class SubstackSubscribeBackJob < ApplicationJob
  queue_as :default

  limits_concurrency to: 1, key: "substack_subscribe_back", duration: 15.minutes

  def perform
    Substack::SubscribeBack.execute
  end
end
