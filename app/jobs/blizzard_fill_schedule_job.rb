# frozen_string_literal: true

# Schedules Blizzard Notes into every free slot of the next few hours (a text
# group on the hour, quotations one and two minutes past, and every third hour
# an unattached note three minutes past; see SlotFinder), each a fresh
# weighted pick. Every scheduled Note goes into its repost's history straight
# away, so the cooldown keeps the next pick from repeating it. When no text
# group is eligible, an unattached note takes its slot; when no unattached
# note is eligible, its own slot is left empty.
class BlizzardFillScheduleJob < ApplicationJob
  include JobProgressReporting

  queue_as :default

  MAX_HOURS = 48
  PACING = 1 # second between Notes, to stay under Substack's rate limit
  # Consecutive failures that mean something's wrong (a stale cookie, say)
  # rather than one bad pick; the rest of the batch is skipped.
  GIVE_UP_AFTER = 3

  def perform(hours)
    hours = hours.to_i.clamp(1, MAX_HOURS)
    client = Substack::Client.new
    slots = Substack::Blizzard::SlotFinder.new(client: client).free_slots(hours: hours)
    failures = 0

    with_progress("blizzard_fill_schedule", label: "Schedule Blizzard Notes (next #{hours} h)", total: slots.size) do |progress|
      slots.each do |trigger_at, kind|
        break if failures >= GIVE_UP_AFTER

        begin
          pick = pick_for(kind)
          Substack::Blizzard::NoteScheduler.execute(pick: pick, trigger_at: trigger_at, client: client) if pick
          failures = 0
        rescue => e
          failures += 1
          Rails.logger.error("[BlizzardFillScheduleJob] #{kind} at #{trigger_at.iso8601}: #{e.class}: #{e.message}")
        ensure
          progress.advance!
          sleep PACING
        end
      end
      raise "Stopped after #{GIVE_UP_AFTER} failures in a row; see the log" if failures >= GIVE_UP_AFTER
    end
  end

  private

  def pick_for(kind)
    pick = Substack::Blizzard::WeightedPicker.execute(dry_run: true, kind: kind)
    pick ||= Substack::Blizzard::WeightedPicker.execute(dry_run: true, kind: "unattached") if kind == "text"
    pick
  end
end
