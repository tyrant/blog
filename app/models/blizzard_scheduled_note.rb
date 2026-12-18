# frozen_string_literal: true

# A Blizzard Note scheduled on Substack: what it reposts (a text group's or
# unattached note's entry, or a quotation), its Substack id and URL, and when it
# goes out. Substack keeps the id when it publishes, so the URL is known from
# the start. A check after trigger_at marks it live, or cancelled when it was
# deleted on Substack (see BlizzardScheduledNoteCheckJob).
class BlizzardScheduledNote < ApplicationRecord
  KINDS = %w[text quotation unattached].freeze
  STATUSES = %w[scheduled live cancelled].freeze

  validates :kind, inclusion: { in: KINDS }
  validates :status, inclusion: { in: STATUSES }
  validates :substack_id, :url, :trigger_at, presence: true

  scope :scheduled, -> { where(status: "scheduled") }
  scope :upcoming, -> { scheduled.order(:trigger_at) }

  # The kind of a pick (WeightedPicker's hash): a quotation has a quotation_id,
  # a text group a categorization_id, an unattached note only a uid.
  def self.kind_of(pick)
    return "quotation" if pick["quotation_id"].present?

    pick["categorization_id"].present? ? "text" : "unattached"
  end

  def scheduled?
    status == "scheduled"
  end

  # The pick's identifiers, as the recorders and NoteRemover take them.
  def history_target
    { categorization_id: categorization_id, uid: uid, quotation_id: quotation_id }
  end
end
