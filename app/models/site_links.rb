# frozen_string_literal: true

# Where Mikey's writing lives off-site. The Join menu and footer link here.
module SiteLinks
  SUBSTACK = "https://mikeyclarke.substack.com"
  SUBSTACK_HANDLE = "mikeyclarke"
  MEDIUM = "https://mikey-clarke.medium.com"
  PATREON = "https://www.patreon.com/c/sexyverseadvice"
  CONTACT_EMAIL = "omg@sexyverse.email"

  def self.substack_subscribe
    "#{SUBSTACK}/subscribe"
  end
end
