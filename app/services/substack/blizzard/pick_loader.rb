# frozen_string_literal: true

# A repost pick as WeightedPicker hands it out (the hash the admin panel, the
# ticker and the scheduler all read), built for a given text group entry,
# unattached note or quotation. #find rebuilds one from the ids a form posts back.
module Substack
  module Blizzard
    module PickLoader
      module_function

      # The pick for these ids, or nil when they no longer point at anything.
      def find(categorization_id: nil, uid: nil, quotation_id: nil)
        if quotation_id.present?
          quotation = SubstackQuotation.find_by(id: quotation_id)
          return quotation && quotation(quotation)
        end
        return if uid.blank?

        if categorization_id.present?
          categorization = Comfy::Cms::Categorization.find_by(id: categorization_id)
          entry = categorization && Array(categorization.data["blizzard"]).find { |e| e["uid"] == uid }
          entry && text(categorization, entry)
        else
          entry = Array(BlizzardScheduleConfig.instance.data["blizzard"]).find { |e| e["uid"] == uid }
          entry && unattached(entry)
        end
      end

      # A quotation repost isn't tracked against a Categorization or
      # BlizzardScheduleConfig entry, so categorization_id/uid stay nil — it's
      # tracked against the SubstackQuotation's own #notes instead, via quotation_id.
      def quotation(quotation)
        {
          "categorization_id" => nil,
          "uid"               => nil,
          "quotation_id"      => quotation.id,
          "text"              => quotation.quotation,
          "body_json"         => QuotationNote.build(quotation),
          "post_url"          => quotation.post_url,
          "template_url"      => Array(quotation.notes).map { |n| n["url"] }.compact.first
        }
      end

      def text(categorization, entry)
        {
          "categorization_id" => categorization.id,
          "uid"               => entry["uid"],
          "text"              => entry["text"],
          "body_json"         => entry["body_json"],
          "post_url"          => categorization.url,
          "template_url"      => Array(entry["notes"]).map { |n| n["url"] }.compact.first
        }
      end

      # An unattached-note repost IS tracked, but against BlizzardScheduleConfig's
      # own entries rather than a post's categorization — categorization_id stays
      # nil (there's no post to look up) while uid carries the entry id, which is
      # how RepostRecorder/RepostTicker tell it apart from an untracked quotation.
      # post_url comes from the entry's own captured preview-card attachment (an
      # unattached note can still reference a post — it's just not ours to track).
      def unattached(entry)
        {
          "categorization_id" => nil,
          "uid"               => entry["uid"],
          "text"              => entry["text"],
          "body_json"         => entry["body_json"],
          "post_url"          => entry["post_url"],
          "template_url"      => Array(entry["notes"]).map { |n| n["url"] }.compact.first
        }
      end
    end
  end
end
