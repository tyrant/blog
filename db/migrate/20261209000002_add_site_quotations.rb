# frozen_string_literal: true

# The quotations that were hardcoded on the site: Sarah Jane Barnett's one per
# novel, and the reader's on /landing. They join the rest on the Reviews page.
class AddSiteQuotations < ActiveRecord::Migration[8.0]
  class Quotation < ActiveRecord::Base
    self.table_name = "substack_quotations"
  end

  SERIES = "https://mikeyclarke.co.nz/the-sex-commandos-thwart-the-third-vaginal-apocalypse"
  BARNETT = {
    author_name: "Sarah Jane Barnett",
    author_url: "https://sarahjanebarnett.net/",
    author_image_url: "https://images.squarespace-cdn.com/content/v1/5c399f8455b02c1720726bc3/" \
                      "a16178bc-005d-48f8-9379-29d3c056c8d1/SJB+author+photo_colour.jpg"
  }.freeze

  QUOTATIONS = [
    BARNETT.merge(quotation: "Witty, inventive and imaginative writing. Also incredibly funny!",
                  post_title: "Part 1: The Knights of Raw Phwoar", post_url: "#{SERIES}/part-one-the-knights-of-raw-phwoar"),
    BARNETT.merge(quotation: "A total blast to read! A really entertaining book and totally unlike anything I've read before.",
                  post_title: "Part 2: The Soviet Sluts Superb", post_url: "#{SERIES}/part-two-the-soviet-sluts-superb"),
    BARNETT.merge(quotation: "This was so much FUN to read! It's really polished. I feel fully invested in the story.",
                  post_title: "Part 3: The Cervical Supremacy", post_url: "#{SERIES}/part-three-the-cervical-supremacy"),
    BARNETT.merge(quotation: "This was brilliant to read - really great pace and characters. The ending was tense!",
                  post_title: "Part 4: The Praetorian Prostitutes", post_url: "#{SERIES}/part-four-the-praetorian-prostitutes"),
    { quotation: "Holy f*** balls your stories are great - I want to be a Sex Commando!" }
  ].freeze

  def up
    position = Quotation.maximum(:position) || -1
    QUOTATIONS.each do |attrs|
      next if Quotation.exists?(quotation: attrs[:quotation])

      Quotation.create!(attrs.merge(platform: "none", topics: ["novels"], position: position += 1))
    end
  end

  def down
    Quotation.where(platform: "none", quotation: QUOTATIONS.pluck(:quotation)).delete_all
  end
end
