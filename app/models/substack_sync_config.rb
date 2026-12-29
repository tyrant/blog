# frozen_string_literal: true

# The account-wide Substack settings (session cookie, author, Reviews pages,
# quotation rotation), which are also the main publication's, Sexyverse Advice:
# where every post syncs unless it's tagged for another (SubstackPublication).
class SubstackSyncConfig < ApplicationRecord
  include SubstackDestination

  NAME = "Sexyverse Advice"
  CATEGORY_LABEL = "Substack"

  # A post with the main publication's own tag stays out of the Section even
  # when it also carries the Section's tag.
  MAIN_TAG = "Shite Advice"

  validates :quotation_rotation_days, numericality: { only_integer: true, greater_than: 0 }
  validates :reviews_page_size, numericality: { only_integer: true, greater_than: 0 }

  def self.instance
    first_or_create!
  end

  # --- Session-cookie health ---------------------------------------------------
  # The unofficial API rides one stored substack.sid cookie; when it expires every
  # sync fails. The client records health at its choke point (transition-only, so
  # no write storms) and the admin page surfaces it. note_* flip only on change;
  # record_check! always stamps (used by the manual "Check now").

  def note_session_failure!(message)
    return unless session_healthy?

    update_columns(session_healthy: false, session_error: message.to_s.first(255), session_checked_at: Time.current)
  end

  def note_session_recovery!
    return if session_healthy? && session_error.blank?

    update_columns(session_healthy: true, session_error: nil, session_checked_at: Time.current)
  end

  def record_check!(healthy:, error: nil)
    update_columns(session_healthy: healthy, session_error: error&.to_s&.first(255), session_checked_at: Time.current)
  end

  # Whether enough days have elapsed since the last rotation for the scheduled
  # (daily-firing) job to rotate again — the runtime override for what used to be
  # a hardcoded weekly cron.
  def quotation_rotation_due?
    quotations_rotated_at.nil? || quotations_rotated_at + quotation_rotation_days.days <= Time.current
  end

  # Switching on starts afresh: the next scan notes who has already subscribed,
  # and only later subscribers are subscribed back to.
  def switch_subscribe_back!(on)
    update!(subscribe_back_enabled: on, subscribe_back_scanned_at: nil, subscribe_back_error: nil)
  end

  # --- As a destination (see SubstackDestination) ------------------------------

  def name = NAME
  def category_label = CATEGORY_LABEL

  # Its posts carry quotations (at the top and in the footer), and keep the
  # audience set on each post.
  def quotations? = true
  def free_only? = false

  # Whether a post files into the Section: once one is set, any post with the
  # Section's tag, unless it also has the main publication's own.
  def in_section?(post)
    return false if section_id.blank?

    names = post.tags.map { it.name.downcase }
    names.include?(section_tag.to_s.downcase) && names.exclude?(MAIN_TAG.downcase)
  end

  # The draft fields that file a post into the Section or the main stream, once
  # a Section is set. Nothing before then, so drafts stay as Substack has them.
  def section_attrs_for(post)
    return {} if section_id.blank?

    { draft_section_id: in_section?(post) ? section_id : nil, section_chosen: true }
  end

  # The ordered Substack draft ids of the Reviews pages: page 1 is reviews_draft_id
  # (its slug/URL is preserved), pages 2..X live in reviews_extra_draft_ids and are
  # auto-created by the syncer. Empty when no page-1 id is configured.
  def reviews_page_ids
    return [] if reviews_draft_id.blank?

    [reviews_draft_id, *Array(reviews_extra_draft_ids)].compact
  end

  # Append an auto-created Reviews page id (pages 2..X). Called by the syncer when
  # a page past the last one is first synced.
  def add_reviews_page_id!(id)
    update!(reviews_extra_draft_ids: Array(reviews_extra_draft_ids) + [id])
  end

  # Every quotation split into Reviews pages, in display order — what each page
  # renders. Always at least one (possibly empty) page.
  def reviews_page_groups
    groups = SubstackQuotation.on_substack_reviews_pages.includes(:substack_user).to_a.each_slice(reviews_page_size).to_a
    groups.empty? ? [[]] : groups
  end

  # How many Reviews pages the page lists and the nav bar show: the pages that
  # exist on Substack (a page is created when it's first synced), plus
  # `including`, a page about to be synced, but never more than the quotations
  # fill. Quotations waiting for a page that hasn't been synced, such as a
  # filling last page, don't add one.
  def reviews_listed_page_count(groups = reviews_page_groups, including: nil)
    [[reviews_page_ids.size, including.to_i].max, groups.size].min
  end

  # Stamp a Reviews page (1-based) as synced with the given fingerprint. One
  # atomic jsonb_set, so concurrent page syncs never clobber each other's stamps.
  def record_reviews_page_fingerprint!(page, fingerprint)
    self.class.where(id: id).update_all([
      "reviews_page_fingerprints = jsonb_set(reviews_page_fingerprints, ARRAY[?]::text[], to_jsonb(?::text))",
      page.to_s, fingerprint
    ])
    reviews_page_fingerprints[page.to_s] = fingerprint
  end

  # Whether a Reviews page (1-based) has ever been synced — i.e. it carries a
  # stamped fingerprint. Pages that haven't (typically a still-filling last
  # page) are left alone by "Resync all synced pages".
  def reviews_page_synced?(page)
    reviews_page_fingerprints.key?(page.to_s)
  end

  # Whether a Reviews page's content differs from what it was last synced with:
  # :never when it hasn't been synced since tracking began, true/false otherwise.
  def reviews_page_changed?(page, group, page_count)
    stored = reviews_page_fingerprints[page.to_s]
    return :never if stored.nil?

    stored != SubstackQuotation.reviews_page_fingerprint(group, page_count)
  end

  # A Reviews page's slug (page is 1-based), as ReviewsPageSyncer creates them.
  def self.reviews_page_slug(page)
    page == 1 ? "reviews" : "reviews-page-#{page}"
  end

  # A review's own link: the Reviews page holding review #number, anchored at
  # its "#N" heading (Substack anchors headings as "§<heading text>").
  def review_url(number)
    page = (number - 1) / reviews_page_size + 1
    "https://#{publication_host}/p/#{self.class.reviews_page_slug(page)}?open=false#%C2%A7#{number}"
  end
end
