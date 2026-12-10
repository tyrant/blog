# frozen_string_literal: true

# Repoints each Terrible Advice post's "… asks" and "My answer" heading links
# from Facebook to the post's own page. See AdviceHeadingLinks.
#
#   rails advice_links:report                      # what would change; changes nothing
#   rails advice_links:apply                       # changes it, after writing a backup to log/
#   rails advice_links:restore BACKUP=log/advice-links-backup-….json   # undoes an apply
namespace :advice_links do
  mirrors = ->(result) { result.mirrors.any? ? "  [also on #{result.mirrors.join(", ")}]" : "" }
  line = lambda do |result|
    post = result.post
    detail = result.detail ? "  — #{result.detail}" : ""
    "  ##{post.id}  #{post.published_at&.to_date}  #{post.title.to_s.truncate(60)}#{detail}#{mirrors.(result)}"
  end

  desc "List which advice posts' heading links would point home, which wouldn't and why (changes nothing)"
  task report: :environment do
    results = AdviceHeadingLinks.scan
    edits = results.select(&:edit?)
    done = results.select { |result| result.status == :done }
    skips = results.select { |result| result.status == :skip }

    puts "#{results.size} posts: #{edits.size} to edit, #{done.size} already done, #{skips.size} left alone."
    if (sample = edits.first)
      puts "", "For example, ##{sample.post.id}'s two links would become:"
      sample.changes.each { |old, new| puts "  #{CGI.unescapeHTML(old)}", "    → #{CGI.unescapeHTML(new)}" }
    end

    puts "", "Left alone (#{skips.size}), by reason:"
    skips.group_by(&:reason).sort_by { |reason, _| AdviceHeadingLinks::REASONS.keys.index(reason) }.each do |reason, group|
      puts "", "#{AdviceHeadingLinks::REASONS.fetch(reason).upcase_first} (#{group.size}):"
      group.each { |result| puts line.(result) }
    end

    puts "", "Already done (#{done.size}):" if done.any?
    done.each { |result| puts line.(result) }

    puts "", "To edit (#{edits.size}):"
    edits.each { |result| puts line.(result) }
    counts = AdviceHeadingLinks::MIRRORS.map { |mirror| "#{edits.count { it.mirrors.include?(mirror) }} on #{mirror}" }
    puts "", "Of those to edit: #{counts.join(", ")}."
  end

  desc "Point advice posts' heading links at their own pages, after backing them up to log/"
  task apply: :environment do
    dir = ENV.fetch("BACKUP_DIR", Rails.root.join("log").to_s)
    edits, path = AdviceHeadingLinks.apply(dir: dir)
    puts "Edited #{edits.size} posts. Backup: #{path}"
    puts "To undo: RAILS_ENV=#{Rails.env} bundle exec rails advice_links:restore BACKUP=#{path}"
  end

  desc "Undo an advice_links:apply from its backup (BACKUP=path)"
  task restore: :environment do
    path = ENV.fetch("BACKUP") { abort "Give the backup file: BACKUP=log/advice-links-backup-….json" }
    restored, skipped = AdviceHeadingLinks.restore(path)
    puts "Restored #{restored.size} posts."
    puts "Skipped #{skipped.size}, changed since the edit: #{skipped.map { "##{it}" }.join(", ")}" if skipped.any?
  end
end
