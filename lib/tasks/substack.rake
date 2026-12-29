# frozen_string_literal: true

namespace :substack do
  # The canonical draft whose below-body template we mirror onto every Substack
  # post. Re-run capture_footer against another draft to change it.
  REFERENCE_FOOTER_DRAFT_ID = "206980888"

  desc "Capture the below-body template from a reference draft into SubstackSyncConfig"
  task :capture_footer, [:draft_id] => :environment do |_t, args|
    template = Substack::TemplateCapturer.execute(draft_id: args[:draft_id].presence || REFERENCE_FOOTER_DRAFT_ID)
    puts "Captured subtitle + #{template.size}-block template."
  end

  desc "Seed the footer only if not already captured — safe to run on every deploy"
  task seed_footer: :environment do
    if SubstackSyncConfig.instance.footer_json.present?
      puts "Substack footer already seeded; skipping."
    else
      Rake::Task["substack:capture_footer"].invoke
    end
  rescue => e
    # Never fail a deploy over a transient Substack/API issue; next deploy retries.
    warn "[substack:seed_footer] skipped: #{e.message}"
  end

  desc "Store quotation authors' most popular posts now (daily job; each author is rechecked weekly)"
  task author_top_posts: :environment do
    QuotationAuthorTopPostsJob.perform_now
    checked = SubstackUser.where.not(top_posts_checked_at: nil)
    puts "#{checked.count} authors checked, #{checked.where("jsonb_array_length(top_posts) > 0").count} with posts."
  end

  desc "Scrape every Substack-linked post for its tags and mirror them into Comfy Tags"
  task import_tags: :environment do
    result = Substack::TagImporter.execute(progress: ->(msg) { puts msg })
    puts "done — #{result.posts_scanned} posts scanned, #{result.tags_seen} tags, #{result.links_created} links created."
  end

  desc "Add each Substack-linked post's missing Comfy tags there, without touching the post (dry-run unless COMMIT=1)"
  task sync_post_tags: :environment do
    commit = ENV["COMMIT"] == "1"
    clients = Hash.new { |cache, host| cache[host] = Substack::Client.new(publication_host: host) }
    added = 0
    Comfy::Blog::Post.includes(:tags).find_each do |post|
      substack_post_id = post.substack_copy_id or next
      client = clients[post.substack_destination.publication_host]
      tagger = Substack::PostTagger.new(post: post, substack_post_id: substack_post_id, client: client)
      missing = commit ? tagger.add_missing : tagger.missing
      added += missing.size
      puts "##{post.id} #{post.slug}: #{missing.map(&:name).join(", ")}" if missing.any?
      sleep 1
    rescue Substack::Client::AuthError
      raise
    rescue Substack::Client::Error => e
      puts "##{post.id} #{post.slug}: skipped, #{e.message.first(200)}"
    end
    puts "#{commit ? "Added" : "Dry run: would add"} #{added} tags."
  end

  desc "Migrate the Whimsy/NSFW/Shite Advice categories to Tags (additive; categories left intact)"
  task migrate_category_tags: :environment do
    result = CategoryTagMigrator.execute
    puts "done — tags #{result.tags.inspect}, #{result.links_created} links created."
  end

  desc "Delete the migrated topical categories once their Tag links are in parity (Phase 2)"
  task retire_category_tags: :environment do
    result = TopicalCategoryRetirer.execute
    puts "deleted: #{result.deleted.inspect}, skipped (not in parity): #{result.skipped.inspect}"
  end

  desc "Add class=caption to Comfy paragraphs matching existing Substack captions (dry-run unless COMMIT=1)"
  task harvest_captions: :environment do
    commit = ENV["COMMIT"] == "1"
    exclude = ENV["EXCLUDE"].to_s.split(",").map(&:strip)
    results = Substack::CaptionHarvester.execute(commit: commit, exclude: exclude, progress: lambda { |r|
      note = r.unmatched.any? ? " UNMATCHED=#{r.unmatched.map { |c| c[0, 30] }.inspect}" : ""
      puts "  ##{r.post_id} #{r.slug.to_s[0, 32].ljust(32)} captions=#{r.captions} marked=#{r.marked}#{note}"
    })
    puts "\n#{commit ? 'Committed' : 'Dry run'}. #{results.size} posts with captions, " \
         "#{results.sum(&:marked)} paragraphs marked, #{results.sum { |r| r.unmatched.size }} unmatched."
  end

  desc "Audit synced posts for manual Substack-only tweaks a resync would clobber (read-only)"
  task scan_divergences: :environment do
    findings = Substack::DivergenceScanner.execute(progress: lambda { |f|
      next if f.flags.empty?

      details = []
      details << "sizes=#{f.image_sizes.inspect}" if f.image_sizes.present?
      details << "captions=#{f.captions.map { |c| c.to_s[0, 30] }.inspect}" if f.captions.present?
      puts "  ##{f.post_id} #{f.slug.to_s[0, 34].ljust(34)} [#{f.flags.join(',')}] #{details.join(' ')}"
    })
    flagged = findings.reject { |f| f.flags.empty? }
    tally = Hash.new(0)
    flagged.each { |f| f.flags.each { |flag| tally[flag.sub(/[+-]\d+$/, '').sub(/^ERROR.*/, 'ERROR')] += 1 } }
    puts "\n#{findings.size} synced posts scanned, #{flagged.size} with divergences."
    puts "by flag: #{tally.sort_by { |_k, v| -v }.to_h.inspect}"
  end

  desc "Backfill post_image_url on featurable quotations missing a cover image (dry-run unless COMMIT=1)"
  task backfill_cover_images: :environment do
    commit = ENV["COMMIT"] == "1"
    client = Substack::Client.new
    # Pull the cover straight from the authoritative post (post_url), not the
    # comment/note — reviews left as Notes don't carry the post's cover. Only
    # post_image_url is ever written, so manual post_url/title stay intact.
    quotations = SubstackQuotation.featurable.where(post_image_url: [nil, ""]).to_a
    resolvable = updated = 0
    quotations.each do |quotation|
      cover = client.get_post(quotation.post_url)["cover_image"]
      if cover.blank?
        puts "  ##{quotation.id} no cover on post (#{quotation.post_title.to_s[0, 40].inspect})"
        next
      end
      resolvable += 1
      if commit
        quotation.update!(post_image_url: cover)
        updated += 1
      end
      puts "  ##{quotation.id} #{commit ? 'set' : 'would set'} cover: #{cover}"
    rescue => e
      warn "  skipped ##{quotation.id} (#{quotation.post_url}): #{e.message}"
    ensure
      sleep 0.5 # gentle pacing over the Substack API
    end
    puts "\n#{commit ? 'Committed' : 'Dry run'}. #{quotations.size} imageless, #{resolvable} resolvable, #{updated} updated."
  end

  desc "Backfill the Substack user id on quotations whose author lacks it, so attribution can @mention them (dry-run unless COMMIT=1)"
  task backfill_author_user_ids: :environment do
    commit = ENV["COMMIT"] == "1"
    client = Substack::Client.new
    quotations = SubstackQuotation.left_joins(:substack_user).where(substack_users: { user_id: nil }).to_a
    resolvable = updated = 0

    quotations.each do |quotation|
      resolved = Substack::QuotationResolver.execute(comment_url: quotation.comment_url, client: client)
      if resolved.author_user_id.blank?
        puts "  ##{quotation.id} no user_id resolved (#{quotation.substack_user&.name.inspect})"
        next
      end

      resolvable += 1
      if commit
        quotation.update!(substack_user: SubstackUser.identify(user_id: resolved.author_user_id,
                                                               handle: resolved.author_handle, name: resolved.author_name))
        updated += 1
      end
      puts "  ##{quotation.id} #{commit ? 'set' : 'would set'} user id: #{resolved.author_user_id} (#{resolved.author_name})"
    rescue => e
      warn "  skipped ##{quotation.id} (#{quotation.comment_url}): #{e.message}"
    ensure
      sleep 0.5 # gentle pacing over the Substack API
    end

    puts "\n#{commit ? 'Committed' : 'Dry run'}. #{quotations.size} missing, #{resolvable} resolvable, #{updated} updated."
  end

  # One-off: Substack forbids changing a published post's type, and the original
  # /p/reviews is a static "page" (no byline/reactions/comments). Recreate it as a
  # newsletter post so it matches pages 2..X. Run AFTER deleting the old page in the
  # Substack UI (which frees the "reviews" slug and removes its nav item).
  REVIEWS_INTRO = "People say such wonderful things! Great gracious gumdrops:"

  desc "Recreate Reviews page 1 as a newsletter post at /p/reviews (run AFTER deleting the old page in the UI)"
  task recreate_reviews_page_1: :environment do
    config  = SubstackSyncConfig.instance
    client  = Substack::Client.new(publication_host: config.publication_host)
    bylines = [{ id: config.author_id, is_guest: false }]

    slug_free = begin
      client.get_post("https://#{config.publication_host}/p/reviews")
      false
    rescue Substack::Client::Error
      true
    end
    abort "The 'reviews' slug is still taken — delete the old page in the Substack UI first." unless slug_free

    created = Substack::Client.retrying_subtitle_rejection do
      client.create_draft(
        title:    "Sexyverse Advice Reviews Page 1",
        subtitle: config.subtitle_for(nil),
        body_doc: { "type" => "doc", "content" => [
          { "type" => "paragraph", "content" => [{ "type" => "text", "text" => REVIEWS_INTRO }] }
        ] },
        bylines:  bylines
      )
    end
    new_id = created.fetch("id")

    begin
      client.update_draft(new_id, slug: "reviews", draft_bylines: bylines)
      client.publish_draft(new_id) # send_email:false default — no subscriber email
    rescue => e
      client.delete_draft(new_id) rescue nil
      abort "Slug/publish failed (#{e.message}); cleaned up draft #{new_id}. /p/reviews still needs attention."
    end

    config.update!(reviews_draft_id: new_id)
    Substack::ReviewsPageSyncer.execute
    puts "Done. /p/reviews is now newsletter post #{new_id}; reviews_draft_id updated; all pages + nav rebuilt."
  end

  desc "Rebuild the Reviews pages from the whole quotation pool now, instead of waiting for the next quotation edit"
  task sync_reviews_page: :environment do
    Substack::ReviewsPageSyncer.execute
    puts "Reviews page sync done."
  end

  desc "Sync the Reviews dropdown in the Substack nav bar with the Reviews pages. Run on prod: a database with fewer pages would remove the rest."
  task sync_nav: :environment do
    created = Substack::NavSyncer.execute
    puts "Nav sync done — created #{created.size} item(s) for post ids #{created.inspect}."
  end

  desc "Re-resolve existing Reply Tracker records from their reply URL (backfills previews, corrects target URLs)"
  task backfill_replies: :environment do
    SubstackReply.find_each do |reply|
      r = Substack::ReplyResolver.execute(reply_url: reply.comment_url)
      reply.update!(
        target_url:     r.target_url,
        substack_user:  SubstackUser.identify(user_id: r.author_user_id, handle: r.author_handle, name: r.author_name),
        replied_at:     r.replied_at.presence || reply.replied_at,
        target_preview: r.target_preview,
        reply_preview:  r.reply_preview,
        ancestor_path:  r.ancestor_path
      )
      puts "backfilled ##{reply.id} → @#{r.author_handle}: #{r.target_preview.to_s[0, 40].inspect}"
    rescue => e
      warn "skipped ##{reply.id} (#{reply.comment_url}): #{e.message}"
    ensure
      sleep 0.5 # gentle pacing over the Substack API
    end
    puts "done."
  end
end
