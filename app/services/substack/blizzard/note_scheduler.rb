# frozen_string_literal: true

# Schedules one repost pick (WeightedPicker's hash) as a Substack Note going
# out at trigger_at, and records it straight away: in the pick's Note-posting
# history, timestamped trigger_at so the repost cooldown counts it from now,
# and as a BlizzardScheduledNote that a job checks once it should be live.
# Substack keeps the draft's id when it publishes, so the Note's URL is known
# now. Runs anywhere, the prod server included: Cloudflare blocks scripted
# posting but not scheduling.
module Substack
  module Blizzard
    class NoteScheduler
      include ServiceInterface

      arguments :pick, :trigger_at, client: nil

      # The check waits this long past trigger_at: Substack can take a few
      # minutes to show a newly published Note.
      CHECK_AFTER = 10.minutes
      MIN_LEAD = 1.minute

      def execute
        @client ||= Substack::Client.new
        raise ArgumentError, "Nothing to schedule" if @pick.blank? || @pick["body_json"].blank?
        raise ArgumentError, "Pick a time at least a minute from now" if @trigger_at < MIN_LEAD.from_now

        note = ScheduledNoteBody.build(@pick)
        attachment_ids = note.attachment_urls.filter_map { |url| @client.create_attachment(url) }
        draft = NoteParser.comment(@client.create_note_draft(note.body_json, trigger_at: @trigger_at, attachment_ids: attachment_ids))

        begin
          scheduled = record!(draft["id"], NoteParser.plaintext(note.body_json))
        rescue
          discard_draft(draft["id"])
          raise
        end

        BlizzardScheduledNoteCheckJob.set(wait_until: @trigger_at + CHECK_AFTER).perform_later(scheduled.id)
        SlotFinder.forget_taken
        scheduled
      end

      private

      def record!(substack_id, text)
        timestamp = @trigger_at.utc.iso8601
        url = NoteParser.build_note_url(@pick["template_url"], substack_id)

        BlizzardScheduledNote.transaction do
          scheduled = BlizzardScheduledNote.create!(
            kind:              BlizzardScheduledNote.kind_of(@pick),
            categorization_id: @pick["categorization_id"],
            uid:               @pick["uid"],
            quotation_id:      @pick["quotation_id"],
            substack_id:       substack_id,
            url:               url,
            trigger_at:        @trigger_at,
            text:              text.to_s.truncate(500)
          )
          if @pick["quotation_id"].present?
            QuotationRecorder.execute(quotation_id: @pick["quotation_id"], url: url, timestamp: timestamp)
          else
            RepostRecorder.execute(categorization_id: @pick["categorization_id"], uid: @pick["uid"], url: url, timestamp: timestamp)
          end
          scheduled
        end
      end

      # A draft Blizzard couldn't record would go out untracked, so take it back.
      def discard_draft(substack_id)
        @client.delete_note(substack_id)
      rescue Substack::Client::Error => e
        Rails.logger.error("[NoteScheduler] could not take back draft #{substack_id}: #{e.message}")
      end
    end
  end
end
