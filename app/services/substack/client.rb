# frozen_string_literal: true

require "net/http"
require "json"

# Thin wrapper over Substack's internal JSON API, authenticated with the stored
# substack.sid session cookie. Unofficial API: fails loudly on auth errors so a
# stale cookie surfaces immediately rather than silently no-op'ing.
module Substack
  class Client
    BASE = "https://substack.com"
    USER_AGENT = "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) " \
                 "AppleWebKit/537.36 (KHTML, like Gecko) Chrome/124.0 Safari/537.36"

    # `param` is the request field Substack's validation rejected (from the
    # response body's errors[0].param, e.g. "draft_subtitle"), when parseable —
    # lets callers retry on a specific field rejection without string-matching
    # the message.
    class Error < StandardError
      attr_reader :param

      def initialize(message, param: nil)
        super(message)
        @param = param
      end
    end
    class AuthError < Error; end
    # Substack wants a fresh (2FA) sign-in before this action — currently any
    # publish. The cookie is fine; no stored session can satisfy it, so callers
    # fall back to a manual publish (SubstackPendingPublish).
    class ReauthRequired < AuthError; end
    class NotFound < Error; end
    # A rate limit or outage met inside .without_waiting.
    class Busy < Error; end

    MAX_RETRIES = 5
    RETRYABLE   = [429, 502, 503, 504].freeze
    OPEN_TIMEOUT = 10
    READ_TIMEOUT = 30

    # Inside the block, a busy Substack raises Busy instead of being waited out.
    # For web pages: a sleeping request ties up one of the server's few app processes.
    def self.without_waiting
      previous = Thread.current[:substack_client_without_waiting]
      Thread.current[:substack_client_without_waiting] = true
      yield
    ensure
      Thread.current[:substack_client_without_waiting] = previous
    end

    def initialize(session_cookie: SubstackSyncConfig.instance.session_cookie,
                   publication_host: SubstackSyncConfig.instance.publication_host)
      @session_cookie = session_cookie
      @publication_host = publication_host
    end

    def get_note(comment_id)
      request(Net::HTTP::Get.new(uri("/api/v1/reader/comment/#{comment_id}")))
    end

    # The logged-in user's own subscriptions; nextCursor is nil on the last page.
    def subscriptions_page(cursor = nil)
      path = "/api/v1/subscriptions/page_v2"
      path += "?cursor=#{cursor}" if cursor
      request(Net::HTTP::Get.new(uri(path)))
    end

    # Leaves a publication as a reader: DELETE /api/v1/free on its own
    # subdomain, with { publication_id } in the body (400s without it).
    # Unofficial and undocumented — Unsubscriber confirms the result with
    # #publication_subscription rather than trusting the 2xx.
    def unsubscribe(subdomain, publication_id)
      req = Net::HTTP::Delete.new(reader_uri(subdomain, "/api/v1/free"))
      req.body = { publication_id: publication_id }.to_json
      request(req)
    end

    # Joins a publication as a free reader: what the inbox's bulk subscribe sends.
    # Unofficial, so callers confirm with #publication_subscription.
    def subscribe(publication_id)
      req = Net::HTTP::Post.new(uri("/api/v1/bulk_signup"))
      req.body = { publications: [Integer(publication_id)], source: "reader2-inbox" }.to_json
      request(req)
    end

    # One page of the owner's notifications, newest first, from just before `before`:
    # { "activityItems", "users", "more" }. Marking them seen is a separate request.
    def activity_page(before = nil)
      path = "/api/v1/activity-feed-web?filter=all"
      path += "&after=#{CGI.escape(before.utc.iso8601(3))}" if before # "after" as in further down the list
      request(Net::HTTP::Get.new(uri(path)))
    end

    # The cookie holder's own subscription to one publication (is_subscribed,
    # is_free_subscribed, membership_state, …).
    def publication_subscription(subdomain)
      request(Net::HTTP::Get.new(reader_uri(subdomain, "/api/v1/subscription")))
    end

    # Profiles are only found by "<id>-<handle>"; the id alone 404s.
    def public_profile(user_id, handle)
      request(Net::HTTP::Get.new(uri("/api/v1/user/#{user_id}-#{handle}/public_profile")))
    end

    # By handle alone (as in substack.com/@<handle>) works too.
    def public_profile_by_handle(handle)
      request(Net::HTTP::Get.new(uri("/api/v1/user/#{handle}/public_profile")))
    end

    # The owner of the publication at `host`, from its (public) homepage preload —
    # there's no unauthenticated publication endpoint. Returns
    # { user_id:, name:, handle: }, or nil when the preload doesn't carry them.
    def publication_author(host)
      html = get_html(URI("https://#{host}/")).gsub('\\"', '"')
      user_id = html[/"author_id":(\d+)/, 1] or return nil
      string = ->(key) { (raw = html[/"#{key}":"((?:[^"\\]|\\.)*)"/, 1]) && JSON.parse(%("#{raw}")) }
      { user_id: user_id.to_i, name: string.("author_name"), handle: string.("author_handle") }
    end

    # A user's current handle, from the redirect substack.com/profile/<id> → /@<handle>.
    def handle_for(user_id)
      target = uri("/profile/#{user_id}")
      req = Net::HTTP::Head.new(target)
      req["User-Agent"] = USER_AGENT
      res = Net::HTTP.start(target.host, target.port, use_ssl: true,
                            open_timeout: OPEN_TIMEOUT, read_timeout: READ_TIMEOUT) { |http| http.request(req) }
      res["Location"].to_s[%r{/@([^/?#]+)}, 1]
    end

    # -- Engagement reads (for SubstackEngagement / Substack Favourites) ---------

    # One page of the publication's posts, newest first: { "posts", "nextCursor" }.
    # 12 is the largest page size the endpoint accepts.
    def archive_page(cursor = nil)
      path = "/api/v1/archive?sort=new&limit=12"
      path += "&cursor=#{CGI.escape(cursor)}" if cursor
      request(Net::HTTP::Get.new(pub_uri(path)))
    end

    # Another publication's most popular posts, as its archive's "Top" tab ranks
    # them: { "posts" }. Works for custom-domain publications too.
    def top_posts(subdomain, limit: 12)
      request(Net::HTTP::Get.new(reader_uri(subdomain, "/api/v1/archive?sort=top&limit=#{Integer(limit)}")))
    end

    # Every comment on one of the publication's posts, each with nested "children".
    def post_comments(post_id)
      request(Net::HTTP::Get.new(pub_uri("/api/v1/post/#{Integer(post_id)}/comments?all_comments=true&sort=oldest_first")))
    end

    # The accounts that liked / restacked a post or a Note (a "comment"), as
    # [{ "id", "name", … }]. Handles aren't included.
    def post_reactors(post_id)   = request(Net::HTTP::Get.new(uri("/api/v1/post/#{Integer(post_id)}/reactors")))
    def post_restackers(post_id) = request(Net::HTTP::Get.new(uri("/api/v1/post/#{Integer(post_id)}/restackers")))
    def note_reactors(note_id)   = request(Net::HTTP::Get.new(uri("/api/v1/comment/#{Integer(note_id)}/reactors")))
    def note_restackers(note_id) = request(Net::HTTP::Get.new(uri("/api/v1/comment/#{Integer(note_id)}/restackers")))

    # A Note's reply threads: { "commentBranches" => [{ "comment", "descendantComments" }], "nextCursor" }.
    def note_replies(note_id, cursor = nil)
      path = "/api/v1/reader/comment/#{Integer(note_id)}/replies"
      path += "?cursor=#{CGI.escape(cursor)}" if cursor
      request(Net::HTTP::Get.new(uri(path)))
    end

    # One page of an account's profile activity (their posts, Notes and restacks),
    # newest first: { "items", "nextCursor" }.
    def profile_feed(user_id, cursor = nil)
      path = "/api/v1/reader/feed/profile/#{Integer(user_id)}"
      path += "?cursor=#{CGI.escape(cursor)}" if cursor
      request(Net::HTTP::Get.new(uri(path)))
    end

    # SubstackSyncConfig#subtitle_for renders a random combination from a
    # template + word lists, with no documented length cap to validate against
    # up front — Substack's own 400 on the "draft_subtitle" param is the only
    # reliable signal a given roll was too long. Wrap a block that both renders
    # a fresh subtitle and submits it (so each retry draws a new combination) to
    # self-heal on that specific rejection instead of failing the whole sync.
    def self.retrying_subtitle_rejection(max_attempts: 5)
      attempts = 0
      begin
        yield
      rescue Error => e
        attempts += 1
        raise if e.param != "draft_subtitle" || attempts >= max_attempts

        retry
      end
    end

    # A cheap authenticated read to verify the session cookie is still valid.
    # Returns true on success; raises AuthError (recorded) if the cookie is dead.
    # Prefers a private draft GET (definitely auth-gated) when a reviews draft is
    # configured, else the logged-in user's subscriptions.
    def verify_session
      draft_id = SubstackSyncConfig.instance.reviews_draft_id
      if draft_id.present? && @publication_host.present?
        request(Net::HTTP::Get.new(pub_uri("/api/v1/drafts/#{draft_id}")))
      else
        request(Net::HTTP::Get.new(uri("/api/v1/subscriptions?tvOnly=false")))
      end
      true
    end

    # A post lives on its publication subdomain, not substack.com — build the API
    # URL from the post URL's host + /p/<slug>.
    def get_post(post_url)
      parsed = URI(post_url.to_s)
      slug = parsed.path[%r{/p/([^/?#]+)}, 1]
      raise Error, "Not a Substack post URL: #{post_url}" if slug.blank? || parsed.host.blank?

      request(Net::HTTP::Get.new(URI("https://#{parsed.host}/api/v1/posts/#{slug}")))
    end

    def create_note(body_json, attachment_ids: [])
      req = Net::HTTP::Post.new(uri("/api/v1/comment/feed"))
      req.body = JSON.generate(
        bodyJson:          body_json,
        tabId:             "for-you",
        replyMinimumRole:  "everyone",
        attachmentIds:     attachment_ids
      )
      request(req)
    end

    # Schedules a Note: Substack keeps it as a draft and publishes it at
    # trigger_at under the same id. Unlike create_note, Cloudflare lets this
    # through from scripts, the prod server included (tested 2026-12-18). It's
    # what the composer's Schedule sends. Returns the draft comment.
    def create_note_draft(body_json, trigger_at:, attachment_ids: [])
      req = Net::HTTP::Post.new(uri("/api/v1/comment/draft"))
      req.body = JSON.generate(
        bodyJson:          body_json,
        surface:           "profile",
        replyMinimumRole:  "everyone",
        trigger_at:        trigger_at.utc.iso8601(3),
        attachmentIds:     attachment_ids
      )
      request(req)
    end

    # One page of the signed-in user's Note drafts, scheduled ones carrying a
    # trigger_at: { "drafts", "hasMore", "nextCursor" }.
    def note_drafts(cursor = nil)
      path = "/api/v1/feed/drafts?limit=50"
      path += "&cursor=#{CGI.escape(cursor)}" if cursor
      request(Net::HTTP::Get.new(uri(path)))
    end

    # Creates a link attachment (the post preview card) to reference via
    # attachment_ids when creating a note. Returns the attachment's id.
    def create_attachment(url)
      req = Net::HTTP::Post.new(uri("/api/v1/comment/attachment"))
      req.body = JSON.generate(url: url, type: "link")
      request(req)["id"]
    end

    def delete_note(comment_id)
      request(Net::HTTP::Delete.new(uri("/api/v1/comment/#{comment_id}")))
    end

    # Draft (full post) endpoints live on the publication subdomain, authenticated
    # with the same session cookie. Unlike note-creation, draft writes are not
    # Cloudflare-blocked from the server IP, so these can run on the prod worker.
    def create_draft(title:, subtitle:, body_doc:, bylines:, audience: "everyone")
      req = Net::HTTP::Post.new(pub_uri("/api/v1/drafts"))
      req.body = JSON.generate(
        draft_title:    title,
        draft_subtitle: subtitle,
        draft_body:     JSON.generate(body_doc),
        type:           "newsletter",
        audience:       audience,
        draft_bylines:  bylines
      )
      request(req)
    end

    def update_draft(draft_id, attrs)
      req = Net::HTTP::Put.new(pub_uri("/api/v1/drafts/#{draft_id}"))
      req.body = JSON.generate(attrs)
      request(req)
    end

    def get_draft(draft_id)
      request(Net::HTTP::Get.new(pub_uri("/api/v1/drafts/#{draft_id}")))
    end

    # The publication's Sections, as [{ "id", "name", … }]. A draft files into
    # one with draft_section_id. Read from the public homepage's preload JSON
    # (pub.sections): the subscriptions API answers 400 on a publication host.
    # Raises when the preloads are missing (a Cloudflare interstitial returns 200
    # without them) rather than reporting no Sections.
    def sections
      json = get_html(pub_uri("/"))[%r{<script[^>]*id="preloads-json"[^>]*>(.*?)</script>}m, 1]
      raise Error, "preloads not found in homepage (blocked or markup changed?)" unless json

      Array(JSON.parse(json).dig("pub", "sections"))
    rescue JSON::ParserError => e
      raise Error, "homepage preloads unparseable: #{e.message}"
    end

    def delete_draft(draft_id)
      request(Net::HTTP::Delete.new(pub_uri("/api/v1/drafts/#{draft_id}")))
    end

    # Publishes (or re-publishes) a draft, without a subscriber email. The syncers
    # never call this — publishing is manual; only the one-off reviews bootstrap
    # rake task does.
    def publish_draft(draft_id, send_email: false)
      req = Net::HTTP::Post.new(pub_uri("/api/v1/drafts/#{draft_id}/publish"))
      req.body = JSON.generate(send_email: send_email)
      request(req)
    end

    # The publication's tags: [{ "id", "name", "slug", … }].
    def publication_tags
      request(Net::HTTP::Get.new(pub_uri("/api/v1/publication/post-tag")))
    end

    # Returns the new tag, in the same shape.
    def create_publication_tag(name)
      req = Net::HTTP::Post.new(pub_uri("/api/v1/publication/post-tag"))
      req.body = JSON.generate(name: name)
      request(req)
    end

    # The ids of the publication tags on one post, published or draft.
    def post_tag_ids(post_id)
      request(Net::HTTP::Get.new(pub_uri("/api/v1/post/#{post_id}/tag"))).map { |link| link["post_tag_id"] }
    end

    # Assigns an existing publication tag (by uuid) to a post/draft. The tag id
    # is a path segment; the body is empty.
    def add_tag(post_id, tag_id)
      request(Net::HTTP::Post.new(pub_uri("/api/v1/post/#{post_id}/tag/#{tag_id}")))
    end

    # Removes a publication tag (by uuid) from a post/draft.
    def remove_tag(post_id, tag_id)
      request(Net::HTTP::Delete.new(pub_uri("/api/v1/post/#{post_id}/tag/#{tag_id}")))
    end

    # Uploads an image (a data: URI) to Substack's CDN; returns the S3 URL to
    # reference from a ProseMirror image node.
    def upload_image(data_uri)
      req = Net::HTTP::Post.new(pub_uri("/api/v1/image"))
      req.body = JSON.generate(image: data_uri)
      request(req)["url"]
    end

    # Creates a publication nav-bar item. A linkUrl pointing at one of the
    # publication's own posts is resolved server-side to that post (link_url is
    # then cleared and post_id set on the stored item). parent_id puts it in that
    # group's dropdown. Returns the item.
    def create_nav_item(link_title:, link_url:, parent_id: nil)
      req = Net::HTTP::Post.new(pub_uri("/api/v1/publication/navigation-bar-item"))
      req.body = JSON.generate({ linkTitle: link_title, linkUrl: link_url, parentId: parent_id }.compact)
      request(req)
    end

    # Creates a nav-bar group: an item with no link, whose sub-items drop down.
    def create_nav_group(title:)
      req = Net::HTTP::Post.new(pub_uri("/api/v1/publication/navigation-bar-item/group"))
      req.body = JSON.generate(title: title)
      request(req)
    end

    def update_nav_item(id, link_title:, link_url:)
      req = Net::HTTP::Put.new(pub_uri("/api/v1/publication/navigation-bar-item/#{id}"))
      req.body = JSON.generate(linkTitle: link_title, linkUrl: link_url)
      request(req)
    end

    def move_nav_item_to_group(id, group_id)
      req = Net::HTTP::Put.new(pub_uri("/api/v1/publication/navigation-bar-item/#{id}/move-to-group"))
      req.body = JSON.generate(groupId: group_id)
      request(req)
    end

    # The publication's custom nav items, groups (is_group) and their sub-items
    # (parent_id) all in one flat list. Substack server-renders these into a page's
    # preload JSON rather than exposing a read endpoint, so we fetch the signed-in
    # settings page, which its own nav editor starts from, and parse them out. The
    # public homepage has them too, but from a cache: read just after a change it
    # lacks the new item, which callers would then create again. Raises (rather than
    # returning []) when the marker is missing or unparseable — a Cloudflare
    # interstitial returns 200 with no marker, and a silent [] would make callers
    # recreate every item.
    def navigation_bar_items
      html = get_html(pub_uri("/publish/settings"))
      key = html.index("navigationBarItems")
      raise Error, "nav items not found in settings page (blocked or markup changed?)" unless key

      extract_nav_array(html, key)
    end

    def delete_nav_item(id)
      request(Net::HTTP::Delete.new(pub_uri("/api/v1/publication/navigation-bar-item/#{id}")))
    end

    # Reorders the nav items under one parent: `ids` is the complete ordered list of
    # a group's sub-items, or of the top-level items (Substack sets each item's
    # siblingRank from its position).
    def reorder_nav_items(ids)
      req = Net::HTTP::Put.new(pub_uri("/api/v1/publication/navigation-bar-item/siblingRank"))
      req.body = JSON.generate(siblingRank: ids)
      request(req)
    end

    private

    # A page as the signed-in author sees it. A lapsed session is redirected to
    # sign in, which raises.
    def get_html(uri)
      raise AuthError, "No Substack session cookie configured" if @session_cookie.blank?

      req = Net::HTTP::Get.new(uri)
      req["Cookie"] = "substack.sid=#{@session_cookie}"
      req["User-Agent"] = USER_AGENT
      res = Net::HTTP.start(uri.host, uri.port, use_ssl: true,
                            open_timeout: OPEN_TIMEOUT, read_timeout: READ_TIMEOUT) { |http| http.request(req) }
      raise Error, "Substack #{uri.path} #{res.code}" unless res.code.to_i.between?(200, 299)

      res.body.to_s.dup.force_encoding(Encoding::UTF_8)
    end

    # The navigationBarItems value is JSON in the preload, which Substack has also
    # served as an escaped string; slice out the bracket-balanced array and
    # unescape it if need be.
    def extract_nav_array(html, key)
      start = html.index("[", key)
      raise Error, "nav array start not found" unless start

      depth = 0
      finish = nil
      html[start..].each_char.with_index do |ch, i|
        depth += 1 if ch == "["
        depth -= 1 if ch == "]"
        (finish = start + i) and break if depth.zero?
      end
      raise Error, "nav array not bracket-balanced" unless finish

      array = html[start..finish]
      begin
        JSON.parse(array)
      rescue JSON::ParserError
        JSON.parse(array.gsub('\\"', '"').gsub('\\\\') { '\\' })
      end
    rescue JSON::ParserError => e
      raise Error, "nav items unparseable: #{e.message}"
    end

    def pub_uri(path)
      raise Error, "No Substack publication host configured" if @publication_host.blank?

      URI("https://#{@publication_host}#{path}")
    end

    # <subdomain>.substack.com, where the substack.sid cookie is valid (unlike a
    # custom domain). The subdomain is checked so it can't redirect the host.
    def reader_uri(subdomain, path)
      raise ArgumentError, "Not a Substack subdomain: #{subdomain.inspect}" unless subdomain.to_s.match?(/\A[a-z0-9-]+\z/i)

      URI("https://#{subdomain}.substack.com#{path}")
    end

    def uri(path)
      URI.join(BASE, path)
    end

    def request(req)
      raise AuthError, "No Substack session cookie configured" if @session_cookie.blank?

      req["Cookie"]       = "substack.sid=#{@session_cookie}"
      req["Content-Type"] = "application/json"
      req["Accept"]       = "application/json"
      req["User-Agent"]   = USER_AGENT

      attempt = 0
      loop do
        attempt += 1
        response = Net::HTTP.start(req.uri.host, req.uri.port, use_ssl: true,
                                   open_timeout: OPEN_TIMEOUT, read_timeout: READ_TIMEOUT) do |http|
          http.request(req)
        end

        busy = RETRYABLE.include?(response.code.to_i)
        raise Busy, "Substack is busy. Try again in a minute." if busy && Thread.current[:substack_client_without_waiting]

        if busy && attempt <= MAX_RETRIES
          backoff_sleep(retry_after(response, attempt))
          next
        end

        return handle(response, req)
      end
    end

    def retry_after(response, attempt)
      [response["Retry-After"].to_i, 10 * attempt].max
    end

    def backoff_sleep(seconds)
      sleep(seconds)
    end

    def handle(response, req)
      case response.code.to_i
      when 200..299
        @authenticated = true
        record_session_health(recovered: true)
        response.body.present? ? JSON.parse(response.body) : {}
      when 401, 403
        raise_refusal(response, req)
      when 404
        raise NotFound, "Substack API 404: #{req.method} #{req.uri.path}: #{response.body.to_s[0, 500]}"
      else
        body = response.body.to_s
        raise Error.new("Substack API #{response.code}: #{body[0, 2000]}", param: error_param(body))
      end
    end

    # A 401/403. Only a dead cookie when nothing has succeeded on this client yet:
    # once a request has gone through with the same cookie, a later refusal is
    # endpoint-specific (e.g. a publish Substack won't allow, or a Cloudflare
    # block), so it's reported as such and doesn't mark the session unhealthy.
    # Either way the response body is kept — it's the only clue to the reason.
    def raise_refusal(response, req)
      detail = "#{req.method} #{req.uri.path} → #{response.code}#{cloudflare?(response) ? " (Cloudflare)" : ""}: " \
               "#{body_excerpt(response.body)}"

      if reauth_required?(response)
        raise ReauthRequired, "Substack requires a fresh 2FA sign-in for #{req.method} #{req.uri.path} — " \
                              "publish it manually in Substack's editor"
      end

      if @authenticated
        raise AuthError, "Substack refused #{detail} — the session cookie worked earlier in this run, so likely not the cookie"
      end

      record_session_health(recovered: false, message: "Substack rejected the session cookie (#{detail})")
      raise AuthError, "Substack rejected the session cookie (#{detail}) — refresh it"
    end

    def reauth_required?(response)
      JSON.parse(response.body.to_s)["type"] == "reauthentication_required"
    rescue JSON::ParserError, TypeError
      false
    end

    def cloudflare?(response)
      response["cf-mitigated"].present? || response.body.to_s.include?("Just a moment...")
    end

    # The body as one short line of text — tags stripped, so a Cloudflare HTML
    # page reads as its message rather than markup.
    def body_excerpt(body)
      body.to_s.gsub(%r{<(script|style)\b.*?</\1>}m, " ").gsub(/<[^>]+>/, " ").squish.first(500)
    end

    # The field Substack's validation rejected, if the body parses as
    # {"errors":[{"param": "...", ...}, ...]} — nil for any other shape.
    def error_param(body)
      JSON.parse(body)["errors"]&.first&.dig("param")
    rescue JSON::ParserError
      nil
    end

    # Record the cookie's health on the config singleton so the admin page can
    # surface an expired session. Best-effort: never let health bookkeeping break
    # an actual request.
    def record_session_health(recovered:, message: nil)
      config = SubstackSyncConfig.instance
      recovered ? config.note_session_recovery! : config.note_session_failure!(message)
    rescue => e
      Rails.logger.warn("[Substack] session-health record failed: #{e.message}")
    end
  end
end
