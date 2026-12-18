# frozen_string_literal: true

# Cancels a scheduled Blizzard Note: deletes its draft on Substack (unless it's
# already gone there), takes it back out of the repost's Note-posting history,
# and marks it cancelled.
module Substack
  module Blizzard
    class ScheduledNoteCanceller
      include ServiceInterface

      arguments :scheduled_note, delete_on_substack: true, client: nil

      def execute
        return unless @scheduled_note.scheduled?

        delete_draft if @delete_on_substack
        NoteRemover.execute(url: @scheduled_note.url, **@scheduled_note.history_target)
        @scheduled_note.update!(status: "cancelled", checked_at: Time.current)
        SlotFinder.forget_taken
      end

      private

      def delete_draft
        (@client || Substack::Client.new).delete_note(@scheduled_note.substack_id)
      rescue Substack::Client::NotFound
        nil # already deleted on Substack
      end
    end
  end
end
