# frozen_string_literal: true

# The Sex Commandos series, one entry per part, shared by the home page cards,
# the novel pages and the series strip. Shop links stay empty until the parts
# are back in stores after PublishDrive; a part's status follows them.
class BookPart
  SERIES_TITLE = "The Sex Commandos Thwart the Third Vaginal Apocalypse"
  SERIES_PITCH = "A hilarious and romantic romp through irresistibly sexy military history."
  PART_COUNT = 5
  SHOPS = { amazon: "Amazon Kindle", apple: "Apple Books", google: "Google Play Books" }.freeze
  PRAISE_BY = { name: "Sarah Jane Barnett", url: "https://sarahjanebarnett.net/" }.freeze

  attr_reader :key, :number, :title, :route, :cover, :cover_large, :pitch, :praise, :shops, :coming

  def initialize(number:, title:, pitch:, key: nil, route: nil, cover: nil, cover_large: nil, praise: nil,
                 shops: {}, free: false, coming: nil)
    @key = key
    @number = number
    @title = title
    @pitch = pitch
    @route = route
    @cover = cover
    @cover_large = cover_large
    @praise = praise
    @shops = shops
    @free = free
    @coming = coming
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
        cover: "1-phwoar-thumb.jpg", cover_large: "1-phwoar-web.jpg",
        pitch: "Britain’s Sex Commandos storm Paris disguised as a particularly frumpy nun convent.",
        praise: "Witty, inventive and imaginative writing. Also incredibly funny!"),
    new(number: 2, key: "superb", title: "The Soviet Sluts Superb", route: :superb_path,
        cover: "2-superb-thumb.jpg", cover_large: "2-superb-web.jpg",
        pitch: "Two hundred Sex Commandos captured. One Mississippi lunkhead escapes.",
        praise: "A total blast to read! A really entertaining book and totally unlike anything I've read before."),
    new(number: 3, key: "supremacy", title: "The Cervical Supremacy", route: :supremacy_path,
        cover: "3-supremacy-thumb.jpg", cover_large: "3-supremacy-web.jpg",
        pitch: "France’s groovy new seismoflirt hierarchy is resculpting civilisation. Be careful what you wish for!",
        praise: "This was so much FUN to read! It's really polished. I feel fully invested in the story."),
    new(number: 4, key: "praetorian", title: "The Praetorian Prostitutes", route: :praetorian_path,
        cover: "4-praetorian-thumb.jpg", cover_large: "4-praetorian-web.jpg",
        pitch: "Half of France adores this gorgeous foreign volcano. Yasmine must annihilate him before she just can’t.",
        praise: "This was brilliant to read - really great pace and characters. The ending was tense!"),
    new(number: 5, title: "The finale", coming: "2027",
        pitch: "The last part, aimed at early-to-mid 2027.")
  ].freeze
end
