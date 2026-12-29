# frozen_string_literal: true

# Someone who newly subscribed to the owner on Substack. One row per person,
# kept for good, so nobody is subscribed back to twice, even after the owner
# unsubscribes from them.
class SubstackSubscribeBack < ApplicationRecord
  STATUSES = {
    "pending"        => "Waiting",
    "subscribed"     => "Subscribed back",
    "already"        => "Already subscribed",
    "no_publication" => "Has no publication",
    "failed"         => "Failed",
    "existing"       => "Subscribed before this was switched on"
  }.freeze
  MAX_ATTEMPTS = 3

  validates :user_id, presence: true, uniqueness: true
  validates :status, inclusion: { in: STATUSES.keys }

  scope :pending, -> { where(status: "pending") }
  scope :recent, -> { where.not(status: "existing").order(created_at: :desc, id: :desc) }

  def status_label = STATUSES.fetch(status)

  def profile_url
    "https://substack.com/@#{handle}" if handle.present?
  end

  def record_failure!(message)
    tries = attempts + 1
    update!(attempts: tries, error: message.to_s.first(255), status: tries >= MAX_ATTEMPTS ? "failed" : "pending")
  end
end
