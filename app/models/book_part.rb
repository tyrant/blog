# frozen_string_literal: true

# The Sex Commandos series, one entry per part, shared by the home page cards,
# the novel pages and the series strip. A part's shop links fill in as it goes
# back into stores after PublishDrive, and its status follows them.
class BookPart
  SERIES_TITLE = "The Sex Commandos Thwart the Third Vaginal Apocalypse"
  SERIES_PITCH = "A hilarious and romantic romp through irresistibly sexy military history."
  PART_COUNT = 5
  SHOPS = { amazon: "Amazon Kindle", apple: "Apple Books", google: "Google Play Books" }.freeze

  attr_reader :key, :number, :title, :route, :cover, :cover_large, :pitch, :shops, :coming

  def initialize(number:, title:, pitch:, key: nil, route: nil, cover: nil, cover_large: nil,
                 shops: {}, free: false, coming: nil)
    @key = key
    @number = number
    @title = title
    @pitch = pitch
    @route = route
    @cover = cover
    @cover_large = cover_large
    @shops = shops
    @free = free
    @coming = coming
  end

  # The part's page, which quotations about it link to.
  def path
    Rails.application.routes.url_helpers.public_send(route) if route
  end

  def self.all
    PARTS
  end

  def self.find(key)
    PARTS.find { _1.key == key.to_s } or raise ActiveRecord::RecordNotFound, "No series part #{key}"
  end

  def free?
    @free
  end

  def coming?
    coming.present?
  end

  def available?
    shops.any?
  end

  def blurb_partial
    "application/blurbs/#{key}" if key
  end

  # Shop name and link for each store the part is in, in SHOPS order.
  def shop_links
    SHOPS.filter_map { |shop, name| [name, shops[shop]] if shops[shop].present? }
  end

  def status
    return "Coming #{coming}" if coming?
    return "Free" if free?

    available? ? "Out now" : "Back in stores soon"
  end

  PARTS = [
    new(number: 1, key: "phwoar", title: "The Knights of Raw Phwoar", route: :phwoar_path, free: true,
        shops: { amazon: "https://www.amazon.com/dp/B0HVBX5CS5" },
        cover: "1-phwoar-thumb.jpg", cover_large: "1-phwoar-web.jpg",
        pitch: "Britain’s Sex Commandos storm Paris disguised as a particularly frumpy nun convent."),
    new(number: 2, key: "superb", title: "The Soviet Sluts Superb", route: :superb_path,
        shops: { amazon: "https://www.amazon.com/dp/B0HVFNY8C8" },
        cover: "2-superb-thumb.jpg", cover_large: "2-superb-web.jpg",
        pitch: "Two hundred Sex Commandos captured. One Mississippi lunkhead escapes."),
    new(number: 3, key: "supremacy", title: "The Cervical Supremacy", route: :supremacy_path,
        shops: { amazon: "https://www.amazon.com/dp/B0HV4ZMH88" },
        cover: "3-supremacy-thumb.jpg", cover_large: "3-supremacy-web.jpg",
        pitch: "France’s groovy new seismoflirt hierarchy is resculpting civilisation. Be careful what you wish for!"),
    new(number: 4, key: "praetorian", title: "The Praetorian Prostitutes", route: :praetorian_path,
        shops: { amazon: "https://www.amazon.com/dp/B0HW7D7JNB" },
        cover: "4-praetorian-thumb.jpg", cover_large: "4-praetorian-web.jpg",
        pitch: "Half of France adores this gorgeous foreign volcano. Yasmine must annihilate him before she just can’t."),
    new(number: 5, title: "The finale", coming: "2027",
        pitch: "The last part, aimed at early-to-mid 2027.")
  ].freeze
end
