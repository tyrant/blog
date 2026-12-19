# frozen_string_literal: true

# Blizzard's hourly pattern of scheduled Notes (a text group on the hour, then
# quotations one and two minutes past, and every third hour an unattached note
# three minutes past) and which of those slots are free. A slot is taken when
# any Note scheduled on Substack goes out in that minute, whether Blizzard
# scheduled it or it was scheduled by hand in the composer.
module Substack
  module Blizzard
    class SlotFinder
      PATTERN = { 0 => "text", 1 => "quotation", 2 => "quotation" }.freeze
      # Every third hour (midnight, 3 am, 6 am … Auckland time), an unattached
      # note follows that hour's quotations.
      UNATTACHED_EVERY = 3
      UNATTACHED_MINUTE = 3
      KINDS = %w[text quotation unattached].freeze
      # Nothing sooner than this, so a slot is never in the past by the time
      # Substack gets it.
      LEAD = 5.minutes
      CACHE_KEY = "blizzard/substack_trigger_times"
      MAX_DRAFT_PAGES = 10

      # Drops the cached Substack schedule, after Blizzard schedules or cancels.
      def self.forget_taken
        Rails.cache.delete(CACHE_KEY)
      end

      def initialize(now: Time.current, client: nil)
        @now = now
        @client = client
      end

      # The first free slot for a pick of this kind.
      def next_free(kind)
        kind = KINDS.include?(kind.to_s) ? kind.to_s : "text"
        hour = @now.beginning_of_hour
        loop do
          pattern_for(hour).each do |minute, slot_kind|
            next unless slot_kind == kind

            slot = hour + minute.minutes
            return slot if free?(slot)
          end
          hour += 1.hour
        end
      end

      # Every free slot between now and `hours` hours from now, as [time, kind]
      # pairs in time order.
      def free_slots(hours:)
        last = @now + hours.to_i.hours
        first = @now.beginning_of_hour
        (0..hours.to_i).flat_map do |offset|
          hour = first + offset.hours
          pattern_for(hour).filter_map do |minute, kind|
            slot = hour + minute.minutes
            [slot, kind] if slot <= last && free?(slot)
          end
        end
      end

      # The slots starting at this hour, as { minute => kind }.
      def pattern_for(hour)
        return PATTERN unless (hour.in_time_zone.hour % UNATTACHED_EVERY).zero?

        PATTERN.merge(UNATTACHED_MINUTE => "unattached")
      end

      def free?(slot)
        slot >= @now + LEAD && !taken.include?(slot.utc.beginning_of_minute.to_i)
      end

      # Minutes (as epoch seconds, UTC) holding a scheduled Note: Substack's own
      # list, cached for five minutes since every Blizzard page render asks, plus
      # Blizzard's records in case the list is unavailable. Substack being
      # unreachable mustn't break the page, so any failure falls back to those.
      def taken
        @taken ||= (substack_trigger_times + BlizzardScheduledNote.scheduled.pluck(:trigger_at))
                     .map { |time| time.utc.beginning_of_minute.to_i }.to_set
      end

      private

      def substack_trigger_times
        Rails.cache.fetch(CACHE_KEY, expires_in: 5.minutes) { fetch_trigger_times }
                   .map { |iso| Time.zone.parse(iso) }
      rescue StandardError => e
        Rails.logger.warn("[SlotFinder] Substack drafts unavailable: #{e.class}: #{e.message}")
        []
      end

      def fetch_trigger_times
        client = @client || Substack::Client.new
        times = []
        cursor = nil
        MAX_DRAFT_PAGES.times do
          page = client.note_drafts(cursor)
          times.concat(Array(page["drafts"]).filter_map { |draft| (draft["comment"] || draft)["trigger_at"] })
          break unless page["hasMore"] && page["nextCursor"].present? && page["nextCursor"] != cursor

          cursor = page["nextCursor"]
        end
        times
      end
    end
  end
end
