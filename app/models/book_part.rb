# frozen_string_literal: true

# The Sex Commandos series, one entry per part, shared by the home page cards,
# the novel pages and the series strip. Shop links stay empty until the parts
# are back in stores after PublishDrive; a part's status follows them.
class BookPart
  SERIES_TITLE = "The Sex Commandos Thwart the Third Vaginal Apocalypse"
  SERIES_PITCH = "A hilarious and romantic romp through irresistibly sexy military history."
  PART_COUNT = 5

  attr_reader :number, :title, :route, :cover, :pitch, :shops, :coming

  def initialize(number:, title:, pitch:, route: nil, cover: nil, shops: {}, free: false, coming: nil)
    @number = number
    @title = title
    @pitch = pitch
    @route = route
    @cover = cover
    @shops = shops
    @free = free
    @coming = coming
  end

  def self.all
    PARTS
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

  def status
    return "Coming #{coming}" if coming?
    return "Free" if free?

    available? ? "Out now" : "Back in stores soon"
  end

  PARTS = [
    new(number: 1, title: "The Knights of Raw Phwoar", route: :phwoar_path, cover: "1-phwoar-thumb.jpg", free: true,
        pitch: "Britain’s Sex Commandos storm Paris disguised as a particularly frumpy nun convent."),
    new(number: 2, title: "The Soviet Sluts Superb", route: :superb_path, cover: "2-superb-thumb.jpg",
        pitch: "Two hundred Sex Commandos captured. One Mississippi lunkhead escapes."),
    new(number: 3, title: "The Cervical Supremacy", route: :supremacy_path, cover: "3-supremacy-thumb.jpg",
        pitch: "France’s groovy new seismoflirt hierarchy is resculpting civilisation. Be careful what you wish for!"),
    new(number: 4, title: "The Praetorian Prostitutes", route: :praetorian_path, cover: "4-praetorian-thumb.jpg",
        pitch: "Half of France adores this gorgeous foreign volcano. Yasmine must annihilate him before she just can’t."),
    new(number: 5, title: "The finale", coming: "2027",
        pitch: "The last part, aimed at early-to-mid 2027.")
  ].freeze
end
