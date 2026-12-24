# frozen_string_literal: true

# Builds a Substack Note body_json from a SubstackQuotation, for the blizzard's
# quotation reposts. Adapted to the Note schema (blockquote + bold/italic/link
# marks; Notes have no heading or paragraph alignment): a bold title — "Sexyverse
# Advice <COMPLIMENT> review #N:" — the italic quote, a 🔗 link to the review on
# its Reviews page, the linked author, and an "all **M** reviews at my Reviews
# Pages" link.
# The post itself rides along as a preview-card attachment (added by the ticker).
module Substack
  module Blizzard
    module QuotationNote
      module_function

      REVIEWS_URL = "https://mikeyclarke.substack.com/p/reviews"
      # "send_love_and_post" leads into a link to one of their posts.
      PRONOUN_WORDING = {
        "she/her" => { "they_are" => "she's", "send_love" => "check her out and/or send her some love.",
                       "send_love_and_post" => "send her some love and/or check out her posts. Here's one you may like:" },
        "he/him" => { "they_are" => "he's", "send_love" => "check him out and/or send him some love.",
                      "send_love_and_post" => "send him some love and/or check out his posts. Here's one you may like:" }
      }.freeze
      NEUTRAL_WORDING = { "they_are" => "they're", "send_love" => "check 'em out and/or send them some love.",
                          "send_love_and_post" => "send them some love and/or check out their posts. Here's one you may like:" }.freeze

      # What the wording draws from the main publication's subtitle variables,
      # and how many values of each it needs: two different compliments and a
      # quantity ("Bags of thanks to the Most Spiffy …, they're cracking").
      WORDING_NEEDS = { "compliment" => 2, "quantity" => 1 }.freeze

      def build(quotation)
        standing = reviews_standing(quotation)
        {
          "type" => "doc",
          "attrs" => { "schemaVersion" => "v1" },
          "content" => [
            title(quotation, standing: standing),
            quote(quotation),
            source(quotation, standing: standing),
            attribution(quotation),
            more_reviews(quotation, standing: standing)
          ]
        }
      end

      # "Sexyverse Advice CRACKING review #3:" — the number is the
      # quotation's place on the Reviews pages, left off when it isn't on them.
      def title(quotation, standing: reviews_standing(quotation))
        number, _total = standing
        review = number ? " review ##{number}:" : " review:"
        {
          "type" => "paragraph",
          "content" => [
            text("Sexyverse Advice ",
                 marks: [{ "type" => "bold" }]),
            text(random_compliment[0]&.upcase,
                 marks: [{ "type" => "bold" }, { "type" => "italic" }]),
            text(review,
                 marks: [{ "type" => "bold" }])
          ]
        }
      end

      # Where the quotation sits on the Reviews pages, which list every quotation
      # in manual order: [its 1-based place, or nil when it isn't on them, and
      # how many the pages hold]. Only pages that exist on Substack count
      # (SubstackSyncConfig#reviews_listed_page_count), so a quotation waiting
      # for a page that hasn't been synced yet, or an unsaved one, has no place
      # and links to its comment instead.
      def reviews_standing(quotation)
        config = SubstackSyncConfig.instance
        ids = SubstackQuotation.on_substack_reviews_pages.pluck(:id)
        pages = config.reviews_listed_page_count(ids.each_slice(config.reviews_page_size).to_a)
        ids = ids.first(pages * config.reviews_page_size)
        index = ids.index(quotation.id) if quotation.id
        [index && index + 1, ids.size]
      end

      def quote(quotation)
        {
          "type" => "blockquote",
          "content" => [{
            "type" => "paragraph",
            "content" => [
              text("\"#{quotation.quotation}\"",
                   marks: [{ "type" => "italic" }])
            ]
          }]
        }
      end

      # The 🔗 points at the review's own spot on its Reviews page — or, for a
      # quotation the pages leave out, at the original comment.
      def source(quotation, standing: reviews_standing(quotation))
        number, _total = standing
        href = number ? SubstackSyncConfig.instance.review_url(number) : quotation.comment_url
        {
          "type" => "paragraph",
          "content" => [
            text("🔗 — "),
            text('blargh-placeholder-text',
                 marks: [link(href)]),
            text('.')
          ]
        }
      end

      # The Note's thanks end with one of the author's most popular posts, at
      # random, when their top posts are known (QuotationAuthorTopPostsJob).
      def attribution(quotation)
        love_link = quotation.substack_user&.random_top_post_url
        { "type" => "paragraph", "content" => attribution_nodes(quotation, love_link: love_link) }
      end

      # "Bags of thanks to the *Most* Spiffy <author>, she's ***cracking***, do
      # check her out and/or send her some love." — two distinct random
      # compliments, so at least two must be configured. With a love_link, it ends
      # "…send her some love and/or check out her posts. Here's one you may
      # like: <love_link>" instead. Shared with the Reviews
      # pages' signature (QuotationBlock.review_signature), which passes the post
      # schema's mark names and a linked-name author in place of the Note
      # schema's and the @mention.
      def attribution_nodes(quotation, bold: "bold", italic: "italic", author_node: author(quotation), love_link: nil)
        compliments = random_compliment(n: 2)
        most_complimented = [
            text("Most ",
                  marks: [{ 'type' => italic }]),
            text("#{compliments[0].to_s.capitalize} ")
          ]
        wording = pronoun_wording(quotation)
        send_love = love_link ? "#{wording["send_love_and_post"]} " : wording["send_love"]
        ending = if check_out?(quotation)
                   [text(", do #{send_love}"), *(love_link ? [text(love_link, marks: [link(love_link)])] : [])]
                 else
                   [text(".")]
                 end

        [
          text("#{random_quantity&.capitalize} of thanks to the "),
          *most_complimented,
          author_node,
          text(", #{wording["they_are"]} "),
          text(compliments[1],
               marks: [{ 'type' => bold }, { 'type' => italic }]),
          *ending
        ]
      end

      # Whether there's somewhere to "check them out": an author on Substack with
      # a link to their profile. A blurb's author, or one on Medium, gets thanks alone.
      def check_out?(quotation)
        quotation.substack_user.present? && quotation.author_profile_url.present?
      end

      def pronoun_wording(quotation)
        PRONOUN_WORDING.fetch(quotation.substack_user&.pronouns.to_s.downcase, NEUTRAL_WORDING)
      end

      # Labelled by handle: display names are often shared, so "@Name" search returns namesakes.
      def author(quotation)
        user = quotation.substack_user
        return text(user&.name, marks: [link(user&.profile_url)]) if user&.user_id.blank?

        {
          "type" => "substack_mention",
          "attrs" => {
            "id" => user.user_id,
            "label" => user.handle.presence || user.name,
            "mentionType" => "user",
            "url" => nil
          }
        }
      end

      # Substack strips an explicit link mark to the reviews page (a page, not a
      # card-able post), but auto-linkifies a bare URL sitting in plain text — so
      # emit the URL unmarked in parens and let Substack turn it into the link.
      # The bold N in "all N reviews" counts every review on the Reviews pages.
      def more_reviews(quotation, standing: reviews_standing(quotation))
        verbs = ['Enjoy', 'Peruse', 'Snuffle up', 'Savour', 'Yum up', 'Chow down', 'Gnaw', 'Gobble', 'Hoick']
        _number, total = standing

        {
          "type" => "paragraph",
          "content" => [
            text("#{verbs.sample} all "),
            text(total.to_s,
                 marks: [{ "type" => "bold" }]),
            text(" reviews at my "),
            text("Reviews Pages",
                  marks: [{ "type" => "bold" }, { "type" => "italic" }]),
            text(": "),
            text('blargh-placeholder-text',
                 marks: [link(REVIEWS_URL)]),
            text('.')
          ]
        }
      end

      def text(string, marks: [])
        node = {
          "type" => "text", 
          "text" => string.to_s 
        }
        node["marks"] = marks if marks.any?
        node
      end

      def link(href)
        { 
          "type" => "link", 
          "attrs" => { "href" => href }
        }
      end

      # What these subtitle variables lack for the wording, each phrased to
      # follow "Subtitle variables"; [] when they'll do. SubstackDestination
      # checks it on save and before syncing.
      def wording_problems(variables)
        WORDING_NEEDS.filter_map do |key, needed|
          next if Array(variables[key]).size >= needed

          "need at least #{needed} “#{key}” #{needed == 1 ? "value" : "values"} for the quotations’ wording"
        end
      end

      # n different compliments at random.
      def random_compliment(n: 1)
        wording_values("compliment", at_least: n).sample(n)
      end

      def random_quantity
        wording_values("quantity", at_least: 1).sample
      end

      # The configured values for key. Raises, rather than leave a blank in a
      # Note or Reviews page, when there are fewer than at_least.
      def wording_values(key, at_least:)
        values = Array(SubstackSyncConfig.instance.subtitle_variables[key])
        return values if values.size >= at_least

        raise SubtitleTemplate::MissingVariables,
              "#{SubstackSyncConfig::NAME}'s subtitle variables have #{values.size} “#{key}” " \
              "#{values.size == 1 ? "value" : "values"}; a quotation needs #{at_least}. Fix them in its Substack settings."
      end
    end
  end
end
