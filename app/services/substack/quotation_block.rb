# frozen_string_literal: true

module Substack
  # Builds and detects the featured-quote blocks. A post-footer unit (#unit)
  # mirrors the Reviews pages: a native "small" post-embed card (its caption
  # *is* the quote, but Substack's mobile CSS hides that caption — kept only for
  # the rich preview) or, without a snapshot, an h4 heading linking the post; a
  # blockquote holding only the italic quote; a "🔗 — <Blizzard-worded thanks to
  # @handle>" signature line, its 🔗 linking the review on its Reviews page;
  # then (spacer: true) a centred h5 "." spacer. Older drafts carry earlier
  # shapes — card + attributed blockquote (± spacer), or heading + blockquote +
  # "." — which are still detected. The template's syncQuotations
  # directive expands into N units; the rotation job finds the run in a draft
  # (of any shape) and swaps them for fresh ones.
  module QuotationBlock
    module_function

    # A post-footer unit (see module docs). spacer: false drops the trailing
    # "." spacer — the current reference layout has none.
    def unit(quotation, spacer: true)
      [card(quotation) || heading(quotation), quote_only_blockquote(quotation),
       review_signature(quotation, href: review_href(quotation)), (trailing_spacer if spacer)].compact
    end

    # Where a footer unit's 🔗 points: the review's own spot on its Reviews page,
    # as in the Blizzard notes — or, for a quotation the pages leave out, the
    # original comment.
    def review_href(quotation)
      number, _total = Blizzard::QuotationNote.reviews_standing(quotation)
      number ? SubstackSyncConfig.instance.review_url(number) : quotation.comment_url
    end

    # A Reviews-page unit: an h4 "#N" numbering the review, the post-embed card
    # (or post-title heading fallback), a blockquote holding only the quote, the
    # signature as its own paragraph beneath it, then an empty h6 spacer. Unlike
    # #unit (the post footer's shape, which rotation/capture detect), the
    # attribution sits outside the blockquote, and names the author with a real
    # Substack mention where it can.
    def review_unit(quotation, number:)
      [review_number(number), card(quotation) || heading(quotation), quote_only_blockquote(quotation),
       review_signature(quotation, author_node: mention(quotation) || review_author(quotation)), review_spacer].compact
    end

    # "#12": the review's 1-based place across all the Reviews pages (the same
    # count as the Blizzard notes' "(12 of M)"), as its own heading so each review
    # can be linked to.
    def review_number(number)
      {
        "type" => "heading",
        "attrs" => { "textAlign" => nil, "level" => 4 },
        "content" => [text("##{number}")]
      }
    end

    # An empty, left-aligned h6 between reviews, there only for vertical spacing.
    def review_spacer
      { "type" => "heading", "attrs" => { "textAlign" => "left", "level" => 6 } }
    end

    def quote_only_blockquote(quotation)
      {
        "type" => "blockquote",
        "content" => [{
          "type" => "paragraph",
          "attrs" => { "textAlign" => "left" },
          "content" => [text("“#{quotation.quotation}”", marks: [{ "type" => "em" }])]
        }]
      }
    end

    # "🔗 — Bags of thanks to the *Most* Gnarly @eva, she's ***cracking***, do
    # check her out…": the 🔗 links href (on the Reviews pages, the original
    # comment; in post footers, the review on its Reviews page); the rest is
    # the Blizzard notes' attribution wording, in post marks, naming the
    # author by author_node (plain @handle unless the caller passes a mention).
    def review_signature(quotation, href: quotation.comment_url, author_node: review_author(quotation))
      nodes = []
      nodes << text("🔗", href: href) if href.present?
      nodes << text(" — ")
      nodes.concat(Blizzard::QuotationNote.attribution_nodes(quotation, bold: "strong", italic: "em", author_node: author_node))

      { "type" => "paragraph", "attrs" => { "textAlign" => "left" }, "content" => nodes }
    end

    # The author as a Substack mention, the node Substack's post editor makes
    # when you pick someone from its @ menu (posts call it "substack_mentions";
    # Notes use a different "substack_mention", see Blizzard::QuotationNote.author).
    # It shows their name linked to their profile, and Substack notifies them
    # when the post is published. nil when there's no Substack user id to
    # mention, so the caller falls back to review_author.
    def mention(quotation)
      user = quotation.substack_user
      name = user&.name.presence || user&.handle.presence
      return nil if user&.user_id.blank? || name.nil?

      {
        "type" => "substack_mentions",
        "attrs" => {
          "name" => name,
          "id" => user.user_id,
          "type" => "user",
          "url" => nil,
          "photo_url" => user.photo_url.presence,
          "uuid" => SecureRandom.uuid
        }
      }
    end

    # Post footers and the top-of-post callout name each author as plain
    # "@handle" text, unlinked: before publishing, the author clicks each one
    # in the Substack editor to turn it into a mention, which also notifies
    # that user. (Reviews pages use #mention instead, and fall back to this
    # only for an author with no Substack user id.) An author without a handle
    # (not on Substack, say) is named as the site names them, linked to their
    # page if there is one, or else thanked as "the Most … reader".
    def review_author(quotation)
      handle = quotation.substack_user&.handle
      return text("@#{handle}") if handle.present?

      text(quotation.author_display_name || "reader", href: quotation.author_profile_url)
    end

    # The heading-only unit (no embed card) — kept for the heading fallback and
    # for callers/tests that want the plain triplet.
    def build(quotation)
      [heading(quotation), blockquote(quotation), spacer].compact
    end

    # Substack's native "small" post-embed, from the stored snapshot, captioned
    # with the quote itself; nil when the quotation has no snapshot (falls back
    # to the heading). nodeId is per-node.
    def card(quotation)
      return nil if quotation.post_embed.blank?

      attrs = quotation.post_embed.merge(
        "nodeId" => SecureRandom.uuid, 
        "size" => "sm", 
        "caption" => "“#{quotation.quotation}”"
      )

      { 
        "type" => "digestPostEmbed", 
        "attrs" => attrs 
      }
    end

    # A centred h5 "." spacer beneath a card unit — matches the reference
    # draft's own spacing between one preview+quote pair and the next.
    def trailing_spacer
      { 
        "type" => "heading", 
        "attrs" => { 
          "textAlign" => "center", 
          "level" => 5 
        }, 
        "content" => [text(".")] 
      }
    end

    # An earlier footer shape's blockquote (no longer built for footers; kept
    # as the reference for detecting it in older drafts): the quote (marked em)
    # as the first paragraph, the attribution (🔗, em-dash, linked commenter)
    # nested below it as a second paragraph.
    def quote_blockquote(quotation)
      attribution_nodes = []
      attribution_nodes << text("🔗", href: quotation.comment_url) if quotation.comment_url.present?
      attribution_nodes << text(" — ")
      attribution_nodes << author(quotation)

      { 
        "type" => "blockquote", 
        "content" => [{ 
          "type" => "paragraph", 
          "attrs" => { 
            "textAlign" => "left" 
          },
          "content" => [text("“#{quotation.quotation}”", marks: [{ "type" => "em" }])] 
        }, { 
          "type" => "paragraph", 
          "attrs" => { "textAlign" => "left" }, 
          "content" => attribution_nodes 
        }] 
      }
    end

    # The post the quotation is about, as a heading linking it; nil when it has
    # no title (a blurb about nothing in particular).
    def heading(quotation)
      return nil if quotation.post_title.blank?

      {
        "type" => "heading", 
        "attrs" => { 
          "textAlign" => nil, 
          "level" => 4 
        },
        "content" => [text(quotation.post_title, href: quotation.post_url)] }
    end

    def blockquote(quotation)
      {
        "type" => "blockquote", 
        "content" => [{ 
          "type" => "paragraph", 
          "attrs" => { "textAlign" => "left" }, 
          "content" => quote_line_nodes(quotation) 
        }] 
      }
    end

    # The single top-of-post aside: Substack's native Callout Block holding a
    # one-line quote + 🔗 + attribution (same shape HtmlToProseMirror emits for
    # <p class="callout-block">). As in the post footer, the 🔗 links the review
    # on its Reviews page and the author is plain "@handle" text, made into a
    # mention by hand.
    def callout(quotation)
      {
        "type" => "calloutBlock",
        "content" => [{
          "type" => "paragraph",
          "attrs" => { "textAlign" => nil },
          "content" => quote_line_nodes(quotation, href: review_href(quotation), author_node: review_author(quotation))
        }]
      }
    end

    def quote_line_nodes(quotation, href: quotation.comment_url, author_node: author(quotation))
      nodes = [text("“#{quotation.quotation}”", marks: [{ "type" => "em" }])]

      if href.present?
        nodes << text(" ")
        nodes << text("🔗", href: href)
      end

      nodes << text(" — ")
      nodes << author_node
      nodes
    end

    def author(quotation)
      text(quotation.substack_user&.name, href: quotation.substack_user&.profile_url)
    end

    # A centred "." separator paragraph after each quote.
    def spacer
      { 
        "type" => "paragraph", 
        "attrs" => { "textAlign" => "center" }, 
        "content" => [text(".")] 
      }
    end

    # Replace the contiguous run of quotation units in an existing draft body
    # with fresh ones (same count), in place. Units may be either shape (see
    # module docs) and a run may mix both, e.g. mid-migration. Returns the
    # content unchanged when no run is found.
    def rotate(content, quotations)
      start = (0...content.size).find { |i| triplet_at?(content, i) }
      return content unless start

      count, stop = walk_units(content, start)
      spaced = spaced_run?(content, start)
      fresh = quotations.first(count).flat_map { |quotation| unit(quotation, spacer: spaced) }
      content[0...start] + fresh + content[stop..]
    end

    # Whether the run starting at index has "." spacers after its units.
    def spaced_run?(content, index)
      return period_heading?(content[index + 3]) if footer_unit?(content, index)

      !card_without_spacer?(content, index)
    end

    # Walks a contiguous run of quotation units starting at index, returning
    # [unit count, index just past the run].
    def walk_units(content, index)
      count = 0
      offset = index
      while (length = unit_length_at(content, offset))
        count += 1
        offset += length
      end
      [count, offset]
    end

    # A quotation unit at index: any shape (see module docs). Returns the
    # block length of the unit found there (2 or 3), or nil if none matches.
    def unit_length_at(content, index)
      return (period_heading?(content[index + 3]) ? 4 : 3) if footer_unit?(content, index)
      return 3 if card_with_trailing_spacer?(content, index)
      return 2 if card_without_spacer?(content, index)
      return 2 if quotation_lead?(content[index]) && attribution_paragraph?(content[index + 1])
      return 3 if quotation_lead?(content[index]) && blockquote_em?(content[index + 1]) && paragraph?(content[index + 2])

      nil
    end

    # The current footer shape (#unit): card or post heading, a quote-only
    # blockquote, then the signature paragraph led by a linked 🔗.
    def footer_unit?(content, index)
      quotation_lead?(content[index]) &&
        blockquote_em?(content[index + 1]) && Array(content[index + 1]["content"]).size == 1 &&
        signature_paragraph?(content[index + 2])
    end

    def signature_paragraph?(block)
      return false unless paragraph?(block)

      first = Array(block["content"]).first.to_h
      first["text"] == "🔗" && Array(first["marks"]).any? { |mark| mark["type"] == "link" }
    end

    # An earlier card shape: a post-embed card, a blockquote carrying both
    # the quote and (nested as a second paragraph) its attribution, then a
    # centred "." heading spacer.
    def card_with_trailing_spacer?(content, index)
      post_embed_card?(content[index]) &&
        attributed_blockquote?(content[index + 1]) &&
        period_heading?(content[index + 2])
    end

    # An earlier reference layout: a post-embed card and its attributed
    # blockquote with no "." spacer after them (e.g. straight into a button).
    def card_without_spacer?(content, index)
      post_embed_card?(content[index]) &&
        attributed_blockquote?(content[index + 1]) &&
        !period_heading?(content[index + 2]) && !period_paragraph?(content[index + 2])
    end

    def period_paragraph?(block)
      paragraph?(block) && Array(block["content"]).any? { |node| node["text"].to_s.strip == "." }
    end

    def period_heading?(block)
      return false unless block.is_a?(Hash) && block["type"] == "heading"

      Array(block["content"]).any? { |node| node["text"].to_s.strip == "." }
    end

    # A blockquote whose first paragraph is the em-marked quote and whose
    # second paragraph is the attribution (carries a link mark).
    def attributed_blockquote?(block)
      return false unless blockquote_em?(block)

      attribution_para = Array(block["content"])[1]
      Array(attribution_para&.dig("content")).any? { |node| Array(node["marks"]).any? { |mark| mark["type"] == "link" } }
    end

    def triplet_at?(content, index)
      !unit_length_at(content, index).nil?
    end

    # The card unit's marker block: a right-aligned paragraph carrying a 🔗
    # link, i.e. an `attribution` output.
    def attribution_paragraph?(block)
      return false unless block.is_a?(Hash) && block["type"] == "paragraph" && block.dig("attrs", "textAlign") == "right"

      Array(block["content"]).any? { |node| node["text"] == "🔗" && Array(node["marks"]).any? { |mark| mark["type"] == "link" } }
    end

    def quotation_lead?(block)
      heading_post_link?(block) || post_embed_card?(block)
    end

    def post_embed_card?(block)
      block.is_a?(Hash) && block["type"] == "digestPostEmbed"
    end

    def paragraph?(block)
      block.is_a?(Hash) && block["type"] == "paragraph"
    end

    def heading_post_link?(block)
      block.is_a?(Hash) && block["type"] == "heading" && link_href(block).to_s.include?("/p/")
    end

    def blockquote_em?(block)
      return false unless block.is_a?(Hash) && block["type"] == "blockquote"

      para = Array(block["content"]).first
      Array(para&.dig("content")).any? { |node| Array(node["marks"]).any? { |mark| mark["type"] == "em" } }
    end

    def text(string, href: nil, marks: [])
      marks = marks.dup
      marks << link(href) if href.present?
      node = { "type" => "text", "text" => string.to_s }
      node["marks"] = marks if marks.any?
      node
    end

    def link(href)
      { "type" => "link", "attrs" => { "href" => href, "target" => "_blank",
                                       "rel" => "noopener noreferrer nofollow", "class" => nil } }
    end

    def link_href(block)
      Array(block["content"]).each do |node|
        Array(node["marks"]).each { |mark| return mark.dig("attrs", "href") if mark["type"] == "link" }
      end
      nil
    end
  end
end
