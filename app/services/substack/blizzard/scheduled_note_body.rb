# frozen_string_literal: true

# What Blizzard sends Substack to schedule a pick (WeightedPicker's hash): the
# Note's body and the URLs to show as preview cards. It's the Note the
# copy-and-paste workflow ends up with:
# - A text group or unattached note: its stored body as is (its post link stays
#   in the text), and a card for its post.
# - A quotation: QuotationNote's body without the "all N reviews at my Reviews
#   Pages" paragraph (pasting by hand, that's deleted once its card appears),
#   each link showing its URL rather than QuotationNote's placeholder, and cards
#   for the author's post (when the thanks end with one) and the Reviews page.
module Substack
  module Blizzard
    module ScheduledNoteBody
      module_function

      # QuotationNote's link text, which the composer swaps for the URL on paste.
      PLACEHOLDER = "blargh-placeholder-text"

      Result = Struct.new(:body_json, :attachment_urls, keyword_init: true)

      def build(pick)
        body = pick["body_json"].deep_dup
        return quotation(body) if pick["quotation_id"].present?

        Result.new(body_json: body, attachment_urls: [pick["post_url"]].compact_blank)
      end

      def quotation(body)
        body["content"] = Array(body["content"]).reject { |node| NoteParser.link_hrefs(node).include?(QuotationNote::REVIEWS_URL) }
        show_link_urls!(body)
        author_post = NoteParser.link_hrefs(body["content"].last).last
        cards = [(author_post if author_post.to_s.include?("/p/")), QuotationNote::REVIEWS_URL].compact
        Result.new(body_json: body, attachment_urls: cards)
      end

      def show_link_urls!(node)
        href = Array(node["marks"]).find { |mark| mark["type"] == "link" }&.dig("attrs", "href")
        node["text"] = href if node["text"] == PLACEHOLDER && href.present?
        Array(node["content"]).each { |child| show_link_urls!(child) }
      end
    end
  end
end
