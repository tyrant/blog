# frozen_string_literal: true

require "nokogiri"

# Points the two headings of a Terrible Advice post back at the post itself.
#
# Nearly every advice post opens its two halves with linked headings:
#
#   <h2><a href="https://www.facebook.com/groups/…">Tóta asks</a></h2>
#   …the question…
#   <h2><a href="https://www.facebook.com/groups/…?comment_id=…">My answer</a></h2>
#   …the answer…
#
# Both links go to the Facebook group the question came from. This repoints
# them to the post's own page on the site (https://mikeyclarke.co.nz/blog/…),
# so every copy of the post (Substack, Medium, Patreon) links home.
#
# Only a post that fits exactly is edited: two linked headings, "… asks" then
# "My answer", each wholly one link, both to Facebook. Only those two href
# values change. The rest of the stored HTML is left byte for byte, and the
# post's rendered page must come out the same as before apart from the two
# links, or the post is left alone. Everything else is reported with a reason.
#
# Usage (see lib/tasks/advice_links.rake): scan to see what would change,
# apply to change it (writing a backup first), restore(backup) to undo.
class AdviceHeadingLinks
  ASKS = /\A\S.* asks\z/i
  ANSWER = /\AMy answer\z/i
  FACEBOOK = /(\A|\.)facebook\.com\z/i
  MIRRORS = %w[Substack Medium Patreon].freeze

  # Why a post is left alone, in the order the report lists them: near misses
  # first, then posts not in the format at all, then drafts.
  REASONS = {
    one_link: "only one linked heading",
    more_links: "more than two linked headings",
    other_headings: "headings aren't \"… asks\" then \"My answer\"",
    part_link: "a heading is only partly a link",
    elsewhere: "links go somewhere other than Facebook",
    unmatched: "markup too unusual to edit exactly",
    unrendered: "page wouldn't render the same apart from the two links",
    no_links: "no linked headings (not in the asks / answer format)",
    no_content: "no content",
    draft: "draft, so its address could still change"
  }.freeze

  # One post's verdict. status is :edit, :done (already points home) or :skip,
  # with a reason (a REASONS key) and detail; changes holds [old raw href, new
  # raw href] pairs for an :edit.
  Result = Struct.new(:post, :status, :reason, :detail, :changes, :html, :cache, :mirrors, keyword_init: true) do
    def edit? = status == :edit
  end

  def self.scan(scope = Comfy::Blog::Post.all)
    # A bare context (a rake task) may not have drawn the routes yet, and the
    # blog's "/blog" prefix in post.url comes from drawing them.
    Rails.application.routes_reloader.execute_unless_loaded
    scope.includes(:fragments, :site, categorizations: :category).order(:published_at, :id).map { |post| new(post).result }
  end

  # Edits every post that scans as :edit, after writing them all to a backup
  # file (old and new content), and returns [results, backup path].
  def self.apply(dir:, scope: Comfy::Blog::Post.all, now: Time.current)
    edits = scan(scope).select(&:edit?)
    path = File.join(dir, "advice-links-backup-#{now.strftime("%Y%m%d-%H%M%S")}.json")
    File.write(path, JSON.pretty_generate(edits.map { |result| backup_entry(result) }))
    Comfy::Blog::Post.transaction do
      edits.each do |result|
        content_fragment(result.post).update_columns(content: result.html, updated_at: now)
        result.post.update_columns(content_cache: result.cache, updated_at: now)
      end
    end
    [edits, path]
  end

  # Puts back what a backup file recorded, for each post still exactly as the
  # edit left it; one changed since is skipped. Returns [restored, skipped] ids.
  def self.restore(path, now: Time.current)
    restored = []
    skipped = []
    Comfy::Blog::Post.transaction do
      JSON.parse(File.read(path)).each do |entry|
        post = Comfy::Blog::Post.find_by(id: entry["post_id"])
        fragment = post && content_fragment(post)
        unless fragment && fragment.content == entry["new_content"] && post.read_attribute(:content_cache) == entry["new_cache"]
          skipped << entry["post_id"]
          next
        end

        fragment.update_columns(content: entry["old_content"], updated_at: now)
        post.update_columns(content_cache: entry["old_cache"], updated_at: now)
        restored << post.id
      end
    end
    [restored, skipped]
  end

  def self.content_fragment(post)
    post.fragments.find { |fragment| fragment.identifier == "content" }
  end

  def self.backup_entry(result)
    fragment = content_fragment(result.post)
    { post_id: result.post.id, title: result.post.title,
      old_content: fragment.content, new_content: result.html,
      old_cache: result.post.read_attribute(:content_cache), new_cache: result.cache }
  end

  def initialize(post)
    @post = post
  end

  def result
    return skip(:draft) unless @post.is_published?

    fragment = self.class.content_fragment(@post)
    return skip(:no_content) if fragment.nil? || fragment.content.blank?

    @html = fragment.content.to_s
    linked = Nokogiri::HTML.fragment(@html).css("h2").select { |heading| heading.at_css("a") }
    texts = linked.map { |heading| heading.text.squish }.join(" / ")
    reason = shape_problem(linked)
    return skip(reason, texts) if reason

    url = home_url
    return result_for(:done, nil) if linked.all? { |heading| heading.at_css("a")["href"] == url }

    hosts = linked.map { |heading| link_host(heading.at_css("a")["href"]) }
    return skip(:elsewhere, hosts.uniq.join(", ")) unless hosts.all? { FACEBOOK.match?(it.to_s) }

    edit(fragment, url, linked)
  end

  private

  def shape_problem(linked)
    texts = linked.map { |heading| heading.text.squish }
    return :no_links if linked.empty?
    return :one_link if linked.size == 1
    return :more_links if linked.size > 2
    return :other_headings unless ASKS.match?(texts[0]) && ANSWER.match?(texts[1])

    whole = linked.all? do |heading|
      links = heading.css("a")
      links.size == 1 && links.first.text.squish == heading.text.squish
    end
    :part_link unless whole
  end

  def edit(fragment, url, linked)
    new_href = ERB::Util.html_escape(url)
    html = @html.dup
    changes = []
    # The raw markup of each linked heading, in order, so the href is swapped
    # exactly where it sits (raw, with any &amp; as stored).
    headings = @html.to_enum(:scan, %r{<h2\b[^>]*>.*?</h2>}im).map { Regexp.last_match }
                    .select { |match| match[0].match?(/<a\b/i) }
    return skip(:unmatched) unless headings.size == 2

    headings.zip(linked).reverse_each do |match, heading|
      hrefs = match[0].scan(/\bhref\s*=\s*"([^"]*)"/i).flatten
      return skip(:unmatched) unless hrefs.size == 1
      return skip(:unmatched) unless CGI.unescapeHTML(hrefs.first) == heading.at_css("a")["href"]

      changes.unshift([hrefs.first, new_href])
      html[match.begin(0), match[0].size] = match[0].sub(/(\bhref\s*=\s*")[^"]*(")/i) { "#{$1}#{new_href}#{$2}" }
    end

    # The page must render exactly as it does now, with only the content's two
    # links changed: its cached page, with the old content swapped for the new.
    old_cache = @post.read_attribute(:content_cache).to_s
    cache = render_with(fragment, html)
    unless old_cache.include?(@html) && cache == old_cache.sub(@html) { html }
      return skip(:unrendered)
    end

    result_for(:edit, nil, changes: changes, html: html, cache: cache)
  end

  # The page as it would render with the edited content, without saving.
  def render_with(fragment, html)
    original = fragment.content
    fragment.content = html
    @post.render
  ensure
    fragment.content = original
    fragment.clear_attribute_changes([:content])
  end

  def home_url
    "https://#{@post.site.hostname}#{@post.url(relative: true)}"
  end

  def link_host(href)
    URI.parse(href.to_s).host
  rescue URI::InvalidURIError
    nil
  end

  def mirrors
    labels = @post.categorizations.map { |categorization| categorization.category&.label }
    MIRRORS.select { |mirror| labels.include?(mirror) }
  end

  def skip(reason, detail = nil) = result_for(:skip, reason, detail: detail.presence)

  def result_for(status, reason, **attrs)
    Result.new(post: @post, status: status, reason: reason, mirrors: mirrors, **attrs)
  end
end
