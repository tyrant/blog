# frozen_string_literal: true

# Picks the next entry to suggest reposting, weighted by popularity — always available
# (no due/interval gating; posting is manual, so there's no pace to throttle).
#
# The candidate set + weights come from RepostOdds (postable entries on off-cooldown posts,
# weight = 1 + sum of note likes) — the same source the admin leaderboard shows, so
# the displayed odds match what actually fires. dry_run (what the admin page always
# uses) previews without claiming; a non-dry-run pick stamps last_reposted_at under
# the config row lock, but nothing currently calls it that way.
module Substack
  module Blizzard
    class WeightedPicker
      include ServiceInterface

      # The repost types a caller can ask for by name (the admin's per-type
      # Regenerate buttons), skipping the odds roll.
      KINDS = %w[text quotation unattached].freeze

      arguments dry_run: false, now: nil, random: nil, kind: nil

      def execute
        @now    ||= Time.current
        @random ||= Random.new
        raise ArgumentError, "Unknown repost kind: #{@kind.inspect}" if @kind && KINDS.exclude?(@kind.to_s)

        config = BlizzardScheduleConfig.instance
        config.with_lock do
          picked = @kind ? pick_kind(@kind.to_s) : pick_by_odds(config)
          config.update!(last_reposted_at: @now) if picked && !@dry_run
          picked
        end
      end

      private

      # One of the three pools, chosen by a roll against the admin-editable odds.
      # [0, quotation_odds) is a SubstackQuotation; [quotation_odds,
      # quotation_odds + unattached_odds) an unattached note
      # (BlizzardScheduleConfig#data); the remainder the per-post text pool. An
      # empty pool (or every quotation on cooldown) falls through to the next.
      def pick_by_odds(config)
        quotation_odds  = config.quotation_odds_pct / 100.0
        unattached_odds = config.unattached_odds_pct / 100.0
        roll = @random.rand

        (roll < quotation_odds && pick_quotation) ||
          (roll < quotation_odds + unattached_odds && pick_unattached) ||
          pick_text
      end

      # Only the named pool, with no fall-through: nil when it has nothing eligible.
      def pick_kind(kind)
        case kind
        when "quotation"  then pick_quotation
        when "unattached" then pick_unattached
        else pick_text
        end
      end

      def pick_quotation
        quotation = random_quotation
        quotation && hydrate_quotation(quotation)
      end

      def pick_unattached
        picked = weighted_sample(UnattachedOdds.execute(now: @now))
        picked && hydrate_unattached(picked)
      end

      def pick_text
        picked = weighted_sample(RepostOdds.execute(now: @now))
        picked && hydrate(picked)
      end

      # Same cooldown_hours window as RepostOdds/UnattachedOdds, applied per
      # quotation via its own #notes (a quotation repost isn't tracked against a
      # BlizzardScheduleConfig entry, so it can't share their eligible/candidate
      # helpers — see hydrate_quotation below).
      def random_quotation
        cutoff = @now - BlizzardScheduleConfig.instance.cooldown_hours.to_i.hours
        SubstackQuotation.on_substack.shareable.reject { |quotation| quotation_on_cooldown?(quotation, cutoff) }.sample(random: @random)
      end

      def quotation_on_cooldown?(quotation, cutoff)
        latest = Array(quotation.notes).filter_map { |note| Time.zone.parse(note["timestamp"].to_s) rescue nil }.max
        latest.present? && latest > cutoff
      end

      # A quotation repost isn't tracked against a Categorization or
      # BlizzardScheduleConfig entry, so categorization_id/uid stay nil — it's
      # tracked against the SubstackQuotation's own #notes instead, via quotation_id.
      def hydrate_quotation(quotation)
        {
          "categorization_id" => nil,
          "uid"               => nil,
          "quotation_id"      => quotation.id,
          "text"              => quotation.quotation,
          "body_json"         => QuotationNote.build(quotation),
          "post_url"          => quotation.post_url,
          "template_url"      => nil
        }
      end

      def weighted_sample(candidates)
        total = candidates.sum(&:weight)
        return nil if total <= 0

        threshold = @random.rand(total)
        candidates.each do |candidate|
          threshold -= candidate.weight
          return candidate if threshold < 0
        end
        candidates.last
      end

      # An unattached-note repost IS tracked, but against BlizzardScheduleConfig's
      # own entries rather than a post's categorization — categorization_id stays
      # nil (there's no post to look up) while uid carries the entry id, which is
      # how RepostRecorder/RepostTicker tell it apart from an untracked quotation.
      # post_url comes from the entry's own captured preview-card attachment (an
      # unattached note can still reference a post — it's just not ours to track).
      def hydrate_unattached(candidate)
        entry = candidate.entry
        {
          "categorization_id" => nil,
          "uid"               => entry["uid"],
          "text"              => entry["text"],
          "body_json"         => entry["body_json"],
          "post_url"          => entry["post_url"],
          "template_url"      => Array(entry["notes"]).map { |n| n["url"] }.compact.first
        }
      end

      def hydrate(candidate)
        entry = candidate.entry
        {
          "categorization_id" => candidate.categorization.id,
          "uid"               => entry["uid"],
          "text"              => entry["text"],
          "body_json"         => entry["body_json"],
          "post_url"          => candidate.categorization.url,
          "template_url"      => Array(entry["notes"]).map { |n| n["url"] }.compact.first
        }
      end
    end
  end
end
