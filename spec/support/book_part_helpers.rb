# frozen_string_literal: true

# Every finished part is back in a store now, so specs for the "Back in stores
# soon" state take a real part and drop its shop links.
module BookPartHelpers
  def out_of_stores(part)
    BookPart.new(number: part.number, key: part.key, title: part.title, route: part.route, pitch: part.pitch,
                 cover: part.cover, cover_large: part.cover_large)
  end

  # Serves BookPart.all and BookPart.find with the given part out of stores.
  def take_out_of_stores(key)
    waiting = out_of_stores(BookPart.find(key))
    parts = BookPart.all.map { it.key == waiting.key ? waiting : it }
    allow(BookPart).to receive(:all).and_return(parts)
    allow(BookPart).to receive(:find).and_call_original
    allow(BookPart).to receive(:find).with(key).and_return(waiting)
  end
end

RSpec.configure { |config| config.include BookPartHelpers }
