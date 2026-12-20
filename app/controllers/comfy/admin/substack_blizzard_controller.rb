# frozen_string_literal: true

class Comfy::Admin::SubstackBlizzardController < Comfy::Admin::Cms::BaseController

  DEFAULT_DAYS = 14

  # JSON API consumed by the local Blizzard rake tasks, which authenticate with a
  # Bearer token (BlizzardApiToken) instead of an admin browser session. Without
  # a valid token these fall through to the normal admin sign-in gate.
  #
  # One combined `if:` on purpose: Rails ORs `only:` and `if:` on a skip, which
  # would skip auth for these actions without a token, and for every action
  # with one.
  API_ACTIONS = %w[repost_tick repost_preview quotation_preview repost_confirm].freeze

  skip_before_action :authenticate, if: :blizzard_api_request?
  skip_before_action :verify_authenticity_token, raise: false, if: :blizzard_api_request?
  skip_before_action :verify_authenticity_token, only: :add_note, raise: false, if: -> { request.format.json? }

  def index
    @days = clamp_days(params[:days])
    due   = Substack::Blizzard::DueFinder.execute(max_age_days: @days, title_query: params[:q])
    @due  = comfy_paginate(Kaminari.paginate_array(due), per_page: 20)
    # The filter form fetches just the list, to swap it in place.
    return render(partial: "due_list", locals: { due_page: @due, days: @days }) if request.xhr?

    @config = BlizzardScheduleConfig.instance
    @odds = Substack::Blizzard::RepostOdds.execute.max_by(10, &:weight)
    @next_repost = Substack::Blizzard::WeightedPicker.execute(dry_run: true)
    @blizzard_stats = BlizzardStatSnapshot.current_totals
    @stat_series = stat_series
    @scheduled_notes = BlizzardScheduledNote.upcoming
  end

  # A fresh weighted draw, rendered as the same fragment #index uses — what the
  # "Next repost suggestion" panel's Regenerate buttons fetch, so it can swap in a
  # new pick without navigating (which would otherwise re-roll it anyway). A
  # ?kind= (text, quotation or unattached) draws from that pool alone.
  def next_repost_suggestion
    kind = params[:kind].presence_in(Substack::Blizzard::WeightedPicker::KINDS)
    next_repost = Substack::Blizzard::WeightedPicker.execute(dry_run: true, kind: kind)
    render partial: "next_repost_suggestion", locals: {
      next_repost: next_repost, kind: kind, days: clamp_days(params[:days]), page: params[:page], q: params[:q]
    }
  end

  # The next free slot for a suggestion of this ?kind=, as a datetime-local value.
  # The panel asks for it once it's on screen: finding it can wait on Substack.
  def next_slot
    slot = Substack::Blizzard::SlotFinder.new.next_free(params[:kind])
    render json: { slot: slot.strftime("%Y-%m-%dT%H:%M") }
  end

  # Enqueues a backfill of every Substack post's notes (runs on the prod worker).
  def backfill_all
    BackfillAllJob.perform_later
    flash[:success] = "Backfill started for all posts — reposts will update shortly."
    redirect_to back_path
  end

  # Live progress of the background jobs, polled by the admin's Background jobs
  # panel. Finished jobs are omitted so their bar disappears on completion; failed
  # ones stay so a failure is noticed.
  def job_progress
    render json: JobProgress.where.not(status: "finished").order(:label).map { |p|
      { key: p.key, label: p.label, total: p.total, completed: p.completed,
        percent: p.percent, status: p.status, updated_at: p.updated_at.iso8601 }
    }
  end

  # Enqueues a likes refresh for every Substack note (runs on the prod worker).
  def refresh_likes
    RefreshNotePostLikesJob.perform_later
    flash[:success] = "Likes refresh started — note like-counts will update shortly."
    redirect_to back_path
  end

  # Enqueues a backfill of the unattached-notes pool (BlizzardScheduleConfig#data).
  def backfill_unattached
    BackfillUnattachedNotesJob.perform_later
    flash[:success] = "Backfill started for unattached notes — reposts will update shortly."
    redirect_to back_path
  end

  # Saves the raw JSON text for the unattached-notes pool (paste Note URLs into
  # its "notes" key, then Backfill to turn them into tracked entries).
  def update_notes_json
    if BlizzardScheduleConfig.instance.update(data_json_text: params[:data_json_text])
      flash[:success] = "Unattached notes saved."
    else
      flash[:danger] = "Could not save: #{BlizzardScheduleConfig.instance.errors.full_messages.to_sentence}."
    end
    redirect_to back_path
  end

  # Enqueues a backfill of one post's notes (from the CMS post editor).
  def backfill_post
    post = Comfy::Blog::Post.find_by(id: params[:post_id])
    categorization = post && Comfy::Cms::Categorization
      .joins(:category)
      .find_by(categorized: post, comfy_cms_categories: { label: "Substack" })
    if categorization
      BackfillPostJob.perform_later(categorization.id)
      flash[:success] = "Backfill started for this post’s notes."
    else
      flash[:danger] = "No Substack notes found for this post."
    end
    redirect_back fallback_location: comfy_admin_substack_blizzard_path
  end

  # Phase one: the local ticker asks for the next weighted repost. Returns one
  # hydrated entry (claiming it), or {} when it's not yet time / nothing eligible.
  def repost_tick
    render json: Substack::Blizzard::WeightedPicker.execute || {}
  end

  # Read-only preview of what would be picked next — for the local dry-run.
  def repost_preview
    render json: Substack::Blizzard::WeightedPicker.execute(dry_run: true) || {}
  end

  # A random shareable (or any ?id=) quotation note, built exactly as the ticker
  # would fire it, for the local preview task to post-and-inspect. Nothing is claimed.
  def quotation_preview
    quotation = params[:id].present? ? SubstackQuotation.find(params[:id]) :
      SubstackQuotation.on_substack.shareable.order(Arel.sql("RANDOM()")).first
    render json: (quotation && {
      "text"      => quotation.quotation,
      "post_url"  => quotation.post_url,
      "body_json" => Substack::Blizzard::QuotationNote.build(quotation)
    }) || {}
  end

  # Phase two: record a completed repost (append note to the entry, by uid).
  def repost_confirm
    Substack::Blizzard::RepostRecorder.execute(
      categorization_id: params[:categorization_id],
      uid:               params[:uid],
      url:               params[:url],
      timestamp:         params[:timestamp]
    )
    render json: { ok: true }
  rescue => e
    render json: { ok: false, error: e.message }, status: :unprocessable_content
  end

  # Admin: update the per-post cooldown.
  def update_settings
    BlizzardScheduleConfig.instance.update!(cooldown_hours: params[:cooldown_hours])
    flash[:success] = "Repost settings updated."
  rescue ActiveRecord::RecordInvalid => e
    flash[:danger] = "Could not update settings: #{e.message}"
  ensure
    redirect_to back_path
  end

  # Admin: update the repost-type split (quotation/unattached odds — the
  # remainder goes to the per-post text pool).
  def update_odds
    BlizzardScheduleConfig.instance.update!(
      quotation_odds_pct:  params[:quotation_odds_pct],
      unattached_odds_pct: params[:unattached_odds_pct]
    )
    flash[:success] = "Repost odds updated."
  rescue ActiveRecord::RecordInvalid => e
    flash[:danger] = "Could not update odds: #{e.message}"
  ensure
    redirect_to back_path
  end

  def add_note
    timestamp = note_timestamp(read_note(params[:url])) if params[:url].present?

    if params[:quotation_id].present?
      ok = SubstackQuotation.exists?(params[:quotation_id]) && params[:url].present?
      Substack::Blizzard::QuotationRecorder.execute(
        quotation_id: params[:quotation_id],
        url:          params[:url],
        timestamp:    timestamp
      ) if ok
    else
      target = params[:categorization_id].present? ? Comfy::Cms::Categorization.find(params[:categorization_id]) : BlizzardScheduleConfig.instance
      entry = Array(target.data["blizzard"]).find { |e| e["uid"] == params[:uid] }
      ok = entry && params[:url].present?

      Substack::Blizzard::RepostRecorder.execute(
        categorization_id: params[:categorization_id].presence,
        uid:               params[:uid],
        url:               params[:url],
        timestamp:         timestamp
      ) if ok
    end

    # Automated claiming (WeightedPicker's non-dry-run path) is what used to stamp
    # this; nothing calls that anymore, so a real recorded repost is what now resets
    # the "suggest a new repost every X minutes" pacing.
    BlizzardScheduleConfig.instance.update!(last_reposted_at: Time.current) if ok

    respond_to do |format|
      format.html do
        flash[ok ? :success : :danger] = ok ? "Recorded that repost." : "A note URL is required."
        redirect_back fallback_location: back_path
      end
      format.json do
        render json: { success: ok, history_html: (note_history_html if ok), reposts_html: (quotation_reposts_html if ok),
                       error: ("A note URL is required." unless ok) }.compact,
               status: (ok ? :ok : :unprocessable_entity)
      end
    end
  rescue Substack::Client::Busy => e
    respond_to do |format|
      format.html do
        flash[:danger] = e.message
        redirect_back fallback_location: back_path
      end
      format.json { render json: { success: false, error: e.message }, status: :unprocessable_entity }
    end
  end

  # The Next-repost form's single submit: records the Note URL as a repost of the
  # entry (as #add_note does) and re-seeds the entry's body_json from that same
  # Note's rich content — a server-side read, which is allowed from the prod IP.
  # A URL that isn't a Note URL is rejected outright, with nothing recorded; a
  # re-seed that fails after recording (stale cookie, unreadable body) is
  # reported as a warning, since the repost itself still stands.
  def record_and_reseed
    url = params[:url].to_s.strip
    raise ArgumentError, "Not a Substack note URL" if Substack::NoteParser.comment_id_from_url(url).nil?

    target = params[:categorization_id].present? ? Comfy::Cms::Categorization.find(params[:categorization_id]) : BlizzardScheduleConfig.instance
    raise ArgumentError, "No blizzard entry #{params[:uid]}" unless Array(target.data["blizzard"]).any? { |e| e["uid"] == params[:uid] }

    note = read_note(url)
    Substack::Blizzard::RepostRecorder.execute(
      categorization_id: params[:categorization_id].presence,
      uid:               params[:uid],
      url:               url,
      timestamp:         note_timestamp(note)
    )
    BlizzardScheduleConfig.instance.update!(last_reposted_at: Time.current)

    begin
      entry = Substack::Blizzard::Reseeder.execute(categorization: target.reload, uid: params[:uid], note_url: url, note: note)
    rescue => e
      reseed_error = e.message
    end

    respond_to do |format|
      format.html do
        if reseed_error
          flash[:warning] = "Recorded that repost, but could not re-seed: #{reseed_error}"
        else
          flash[:success] = "Recorded that repost and re-seeded rich text from it (#{entry['text'].to_s.length} chars)."
        end
        redirect_to back_path
      end
      format.json do
        render json: (reseed_error ? { success: true, warning: "Recorded, but could not re-seed: #{reseed_error}" } :
          { success: true, text: entry["text"], html: Substack::NoteParser.to_html(entry["body_json"]) })
          .merge(history_html: note_history_html)
      end
    end
  rescue => e
    respond_to do |format|
      format.html do
        flash[:danger] = "Could not record: #{e.message}"
        redirect_to back_path
      end
      format.json { render json: { success: false, error: e.message }, status: :unprocessable_entity }
    end
  end

  # The suggestion panel's Schedule form: schedules the suggestion on Substack
  # for the time picked (Auckland time) and adds it to its history. A quotation
  # goes out with the body the panel showed (its compliments are random), sent
  # back as body_json.
  def schedule_note
    pick = Substack::Blizzard::PickLoader.find(
      categorization_id: params[:categorization_id], uid: params[:uid], quotation_id: params[:quotation_id]
    ) or raise ArgumentError, "That suggestion no longer exists"
    pick["body_json"] = shown_body_json || pick["body_json"]
    trigger_at = Time.zone.parse(params[:trigger_at].to_s) or raise ArgumentError, "Pick a date and time"

    scheduled = Substack::Blizzard::NoteScheduler.execute(pick: pick, trigger_at: trigger_at)
    message = "Scheduled for #{helpers.blizzard_schedule_time(scheduled.trigger_at)}."

    respond_to do |format|
      format.html do
        flash[:success] = message
        redirect_to back_path
      end
      format.json { render json: { success: true, scheduled: message, history_html: note_history_html } }
    end
  rescue ArgumentError, Substack::Client::Error => e
    respond_to do |format|
      format.html do
        flash[:danger] = "Could not schedule: #{e.message}"
        redirect_to back_path
      end
      format.json { render json: { success: false, error: "Could not schedule: #{e.message}" }, status: :unprocessable_entity }
    end
  end

  # Fills every free slot of the next N hours with scheduled Notes, in the
  # background (its progress shows under Background jobs).
  def schedule_fill
    hours = params[:hours].to_i.clamp(1, BlizzardFillScheduleJob::MAX_HOURS)
    BlizzardFillScheduleJob.perform_later(hours)
    flash[:success] = "Scheduling Notes for the next #{helpers.pluralize(hours, "hour")} — they’ll appear under Scheduled Notes as they’re made."
    redirect_to back_path
  end

  # Cancels a scheduled Note: deletes it on Substack and takes it back out of
  # its repost's history.
  def cancel_scheduled
    note = BlizzardScheduledNote.find_by(id: params[:id])
    if note
      Substack::Blizzard::ScheduledNoteCanceller.execute(scheduled_note: note)
      flash[:success] = "Cancelled the Note scheduled for #{helpers.blizzard_schedule_time(note.trigger_at)}."
    else
      flash[:danger] = "That scheduled Note no longer exists."
    end
    redirect_to back_path
  rescue Substack::Client::Error => e
    flash[:danger] = "Could not cancel: #{e.message}"
    redirect_to back_path
  end

  private

  # The Note body a form sent back (the one it showed), or nil when absent or
  # not a Note document.
  def shown_body_json
    parsed = JSON.parse(params[:body_json].to_s)
    parsed if parsed.is_a?(Hash) && parsed["type"] == "doc" && parsed["content"].is_a?(Array)
  rescue JSON::ParserError
    nil
  end

  # The Note at url as Substack has it — a server-side read, allowed from the
  # prod IP even though writes aren't. nil when it isn't a Note URL, the session
  # cookie is stale, or the lookup otherwise fails; a busy Substack raises, since
  # trying again soon will work.
  def read_note(url)
    comment_id = Substack::NoteParser.comment_id_from_url(url)
    Substack::Client.new.get_note(comment_id) if comment_id.present?
  rescue Substack::Client::Busy
    raise
  rescue Substack::Client::Error
    nil
  end

  # When the Note was made, or now when that's unknown — the same fallback
  # RepostTicker already uses for automated posts.
  def note_timestamp(note)
    (note && Substack::NoteParser.timestamp(Substack::NoteParser.comment(note))) || Time.current.utc.iso8601
  end

  # The Next-repost panel's history line for the entry just recorded, so its
  # script can show the new Note without re-rolling the suggestion.
  def note_history_html
    render_to_string(partial: "note_history", formats: [:html], locals: {
      categorization_id: params[:categorization_id], uid: params[:uid], quotation_id: params[:quotation_id]
    })
  end

  # The Quotations list's reposts line for the quotation just recorded, so its
  # script can show the new Note without reloading the list.
  def quotation_reposts_html
    quotation = SubstackQuotation.find_by(id: params[:quotation_id]) or return
    render_to_string(partial: "comfy/admin/quotations/reposts", formats: [:html], locals: { notes: quotation.notes })
  end

  def back_path
    comfy_admin_substack_blizzard_path(days: clamp_days(params[:days]), page: params[:page].presence, q: params[:q].presence)
  end

  def clamp_days(value)
    (value.presence || DEFAULT_DAYS).to_i.clamp(0, 60)
  end

  # The recorded totals as parallel arrays for the Chart.js "Totals over time" graph.
  def stat_series
    snapshots = BlizzardStatSnapshot.chronological
    {
      labels:  snapshots.map { |s| s.captured_at.in_time_zone("Pacific/Auckland").strftime("%-d %b %H:%M") },
      posts:   snapshots.map(&:posts),
      entries: snapshots.map(&:entries),
      notes:   snapshots.map(&:notes)
    }
  end

  def blizzard_api_request?
    API_ACTIONS.include?(action_name) &&
      BlizzardApiToken.valid?(request.authorization.to_s[/\ABearer (.+)\z/, 1])
  end

end
