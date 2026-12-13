# frozen_string_literal: true

# Full re-sync of every Substack-linked post by enqueuing a SubstackPostSyncJob
# per post, triggered on demand from the "Re-sync all posts now" button. The
# per-post jobs serialize via SubstackPostSyncJob's limits_concurrency, so they
# never burst against Substack no matter how many are enqueued at once; a failed
# enqueue never aborts the run. Never publishes — PostSyncer only writes drafts,
# flagging already-live posts "needs publishing".
#
# Only posts already linked on the publication they now sync to: one that's
# moved (say, tagged Tech after it went to Sexyverse Advice) gets its first
# draft on its new publication from its own Sync button, never in bulk.
class SyncAllSubstackPostsJob < ApplicationJob
  queue_as :default

  def perform
    substack_categorizations.find_each do |categorization|
      post = categorization.categorized
      next unless post && post.substack_destination.category_label == categorization.category.label

      SubstackPostSyncJob.perform_later(post.id)
    rescue => e
      Rails.logger.error("[SyncAllSubstackPostsJob] categorization #{categorization.id}: #{e.message}")
    end
  end

  private

  def substack_categorizations
    Comfy::Cms::Categorization
      .joins(:category)
      .includes(:category)
      .where(comfy_cms_categories: { label: SubstackPublication.category_labels })
      .where.not(data: {})
      .order(:id)
  end
end
