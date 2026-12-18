# frozen_string_literal: true

# Runs a little after a scheduled Blizzard Note's time and settles it:
# - live on Substack: marked live;
# - still a scheduled draft (Substack running late, or the time changed in its
#   composer): its time is updated and the check moved to match;
# - neither, half an hour on: cancelled on Substack, so it comes back out of
#   the repost's Note-posting history.
# Substack can take a few minutes to show a published Note, hence the grace.
class BlizzardScheduledNoteCheckJob < ApplicationJob
  queue_as :default

  RECHECK_IN = 10.minutes
  CANCELLED_AFTER = 30.minutes

  retry_on Substack::Client::Error, wait: 10.minutes, attempts: 6

  def perform(scheduled_note_id)
    note = BlizzardScheduledNote.find_by(id: scheduled_note_id)
    return unless note&.scheduled?

    @client = Substack::Client.new
    @client.get_note(note.substack_id)
    note.update!(status: "live", checked_at: Time.current)
  rescue Substack::Client::NotFound
    settle_missing(note)
  end

  private

  def settle_missing(note)
    if (trigger_at = draft_trigger_at(note))
      note.update!(trigger_at: trigger_at, checked_at: Time.current)
      recheck(note, at: [trigger_at + Substack::Blizzard::NoteScheduler::CHECK_AFTER, RECHECK_IN.from_now].max)
    elsif Time.current < note.trigger_at + CANCELLED_AFTER
      recheck(note, at: RECHECK_IN.from_now)
    else
      Substack::Blizzard::ScheduledNoteCanceller.execute(scheduled_note: note, delete_on_substack: false, client: @client)
    end
  end

  # When the Note is still among the drafts, its (possibly changed) time.
  def draft_trigger_at(note)
    cursor = nil
    Substack::Blizzard::SlotFinder::MAX_DRAFT_PAGES.times do
      page = @client.note_drafts(cursor)
      draft = Array(page["drafts"]).map { |d| d["comment"] || d }.find { |d| d["id"].to_i == note.substack_id }
      return Time.zone.parse(draft["trigger_at"].to_s) || note.trigger_at if draft
      break unless page["hasMore"] && page["nextCursor"].present? && page["nextCursor"] != cursor

      cursor = page["nextCursor"]
    end
    nil
  end

  def recheck(note, at:)
    self.class.set(wait_until: at).perform_later(note.id)
  end
end
