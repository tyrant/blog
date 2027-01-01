# frozen_string_literal: true

module Substack
  # Finds people who newly subscribed to the owner, from Substack's activity feed
  # (the notifications bell; the dashboard's subscriber list wants 2FA), and gives
  # each a free subscription to their own publication in return.
  #
  # The first scan after switching on only notes who is already in the feed. If
  # Substack refuses a subscribe, the feature switches itself off rather than
  # pressing on against its bot protection.
  class SubscribeBack
    TYPES = %w[free_subscription recommended_free_subscription paid_subscription].freeze
    FIRST_LOOK = 2.days
    # Substack keeps one item per day, adding people without moving its timestamp.
    LOOK_BACK = 25.hours
    MAX_PAGES = 60
    MAX_PER_RUN = 20
    PAGE_PAUSE = 2   # seconds
    PERSON_PAUSE = 5 # seconds

    class NotConfirmed < StandardError; end

    FAILURES = [Client::Error, NotConfirmed, JSON::ParserError, SocketError, SystemCallError,
                OpenSSL::SSL::SSLError, Net::OpenTimeout, Net::ReadTimeout].freeze

    def self.execute(**) = new(**).execute

    def initialize(client: Client.new, config: SubstackSyncConfig.instance)
      @client = client
      @config = config
    end

    def execute
      return unless @config.subscribe_back_enabled?

      scan
      subscribe_to_pending
    end

    private

    def scan
      started_at = Time.current
      last_scan = @config.subscribe_back_scanned_at
      status = last_scan ? "pending" : "existing"

      new_subscribers(since: last_scan ? last_scan - LOOK_BACK : FIRST_LOOK.ago).each do |user|
        SubstackSubscribeBack.create_with(handle: user["handle"], name: user["name"], status: status)
                             .find_or_create_by!(user_id: user["id"])
      end
      @config.update!(subscribe_back_scanned_at: started_at)
    end

    def new_subscribers(since:)
      found = {}
      before = nil

      MAX_PAGES.times do |page_index|
        pause PAGE_PAUSE if page_index.positive?
        page = @client.activity_page(before)
        items = Array(page["activityItems"])
        break if items.empty?

        users = Array(page["users"]).index_by { |user| user["id"] }
        items.each { |item| collect(item, users, found) if TYPES.include?(item["type"]) }

        before = items.map { |item| Time.iso8601(item["updated_at"]) }.min - 0.001
        break if before < since || !page["more"]
      end
      found.except(@config.author_id).values
    end

    # One item can stand for several people ("Eva and 3 others subscribed").
    def collect(item, users, found)
      ids = Array(item["recent_sender_ids"])
      ids.each { |id| found[id] ||= users[id] || { "id" => id } }
      return unless item["sender_count"].to_i > ids.size

      Rails.logger.warn("[SubscribeBack] Substack named only #{ids.size} of #{item["sender_count"]} new subscribers")
    end

    def subscribe_to_pending
      SubstackSubscribeBack.pending.order(:id).limit(MAX_PER_RUN).each_with_index do |person, index|
        pause PERSON_PAUSE if index.positive?
        break unless @config.reload.subscribe_back_enabled?

        subscribe_back(person)
      end
    end

    def subscribe_back(person)
      publication = own_publication(person)
      return person.update!(status: "no_publication", error: nil) unless publication

      person.assign_attributes(publication_name: publication["name"], publication_subdomain: publication["subdomain"])
      return person.update!(status: "already", error: nil) if subscribed?(publication)

      return unless subscribe(publication)
      raise NotConfirmed, "Substack didn’t confirm the subscription" unless subscribed?(publication)

      person.update!(status: "subscribed", error: nil)
    rescue Client::AuthError
      raise
    rescue *FAILURES => e
      person.record_failure!(e.message)
    end

    def subscribe(publication)
      @client.subscribe(publication["id"])
      true
    rescue Client::AuthError => e
      @config.update!(subscribe_back_enabled: false, subscribe_back_error: e.message.first(255))
      false
    end

    # Their main publication, unless they only contribute to someone else's.
    def own_publication(person)
      handle = person.handle.presence || @client.handle_for(person.user_id)
      raise Client::NotFound, "No Substack profile found" if handle.blank?

      publication = @client.public_profile(person.user_id, handle)["primaryPublication"]
      publication if publication && publication["author_id"] == person.user_id
    end

    def subscribed?(publication)
      state = @client.publication_subscription(publication["subdomain"])
      state["is_subscribed"] == true || state["is_free_subscribed"] == true
    rescue Client::NotFound
      false
    end

    def pause(seconds) = sleep(seconds)
  end
end
