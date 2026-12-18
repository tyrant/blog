# frozen_string_literal: true

# Takes a Note back out of a repost's Note-posting history, the reverse of
# RepostRecorder/QuotationRecorder: for a scheduled Note that was cancelled
# before it went out. A quotation's history is its own #notes; a text group's
# or unattached note's is its entry's notes (blank categorization_id: the
# BlizzardScheduleConfig singleton's unattached pool).
module Substack
  module Blizzard
    class NoteRemover
      include ServiceInterface

      arguments :url, categorization_id: nil, uid: nil, quotation_id: nil

      def execute
        return remove_from_quotation if @quotation_id.present?

        record = @categorization_id.present? ? Comfy::Cms::Categorization.find_by(id: @categorization_id) : BlizzardScheduleConfig.instance
        entry = record && Array(record.data["blizzard"]).find { |e| e["uid"] == @uid }
        return if entry.nil? || Array(entry["notes"]).none? { |note| note["url"] == @url }

        entry["notes"] = entry["notes"].reject { |note| note["url"] == @url }
        record.data_will_change! # in-place jsonb mutation can dodge dirty-tracking
        record.save!
      end

      private

      def remove_from_quotation
        quotation = SubstackQuotation.find_by(id: @quotation_id)
        return if quotation.nil? || Array(quotation.notes).none? { |note| note["url"] == @url }

        quotation.update!(notes: quotation.notes.reject { |note| note["url"] == @url })
      end
    end
  end
end
