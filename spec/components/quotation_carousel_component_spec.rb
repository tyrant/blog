# frozen_string_literal: true

require 'rails_helper'

RSpec.describe QuotationCarouselComponent, type: :component do
  include ViewComponent::TestHelpers

  def quotation(text, author: nil)
    SubstackQuotation.new(quotation: text, substack_user: author)
  end

  context 'with two quotations' do
    before do
      render_inline described_class.new(quotations: [quotation('Hilarious.', author: SubstackUser.new(name: 'Kathy')),
                                                     quotation("Spat my\n coffee.")])
    end

    it { expect(page).to have_css '.rd-quote', count: 2 }
    it { expect(page).to have_css 'figcaption', text: 'Kathy' }
    it { expect(page).to have_css 'figcaption', text: 'A reader' }
    it { expect(page).to have_css 'blockquote', text: 'Spat my coffee.' }
    it { expect(page).to have_css 'button[aria-label="Next quotation"]' }
  end

  context 'with one quotation' do
    before { render_inline described_class.new(quotations: [quotation('Hilarious.')]) }

    it { expect(page).to have_no_css 'button[aria-label="Next quotation"]' }
  end

  context 'with none' do
    before { render_inline described_class.new(quotations: []) }

    it { expect(page).to have_no_css '.rd-quotes' }
  end
end
