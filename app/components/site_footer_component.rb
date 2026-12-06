# frozen_string_literal: true

# The redesign's footer: tagline, site links and the platforms that carry
# copies of each post.
class SiteFooterComponent < ViewComponent::Base
  def elsewhere
    [["Substack: Sexyverse Advice", SiteLinks::SUBSTACK], ["Medium", SiteLinks::MEDIUM],
     (["Patreon", SiteLinks::PATREON] if SiteLinks::PATREON)].compact
  end
end
