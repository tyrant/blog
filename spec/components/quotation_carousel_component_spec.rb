# frozen_string_literal: true

require 'rails_helper'

RSpec.describe QuotationCarouselComponent, type: :component do
  include ViewComponent::TestHelpers

  def quotation(text, author: nil, **attrs)
    SubstackQuotation.new(quotation: text, substack_user: author, **attrs)
  end

  context 'with two quotations' do
    before do
      render_inline described_class.new(quotations: [quotation('Hilarious.', author: SubstackUser.new(name: 'Kathy')),
                                                     quotation("Spat my\n coffee.")])
    end

    it { expect(page).to have_css '.rd-quote', count: 2 }
    it { expect(page).to have_css 'figcaption', text: 'Kathy' }
    it { expect(page).to have_css 'figcaption', text: 'A reader' }
    it { expect(page).to have_css 'blockquote', exact_text: '“Spat my coffee.”' }
    it { expect(page).to have_css '.rd-quotes[data-controller="carousel clamp"]' }
    it { expect(page).to have_css 'button[aria-label="Next quotation"]' }
    it { expect(page).to have_css '.rd-quotes__nav button:nth-child(2)[data-action="carousel#toggle"][hidden]', visible: :all }
    it { expect(page).to have_css '[data-carousel-interval-value="10000"]' }
    it { expect(page).to have_no_css '.rd-quotes__all' }
    it { expect(page).to have_css '.rd-quotes__toggle svg.rd-quotes__ring circle[data-carousel-target="ring"]', visible: :all }
  end

  context 'with a topic to link to' do
    before { render_inline described_class.new(quotations: [quotation('Hilarious.')], all_reviews: 'novels') }

    it { expect(page).to have_link 'All book reviews', href: '/reviews?type=novels' }
  end

  context 'with one quotation' do
    before { render_inline described_class.new(quotations: [quotation('Hilarious.')]) }

    it { expect(page).to have_no_css 'button[aria-label="Next quotation"]' }
    it { expect(page).to have_no_css '[data-action="carousel#toggle"]', visible: :all }
  end

  context 'with places loaded' do
    let!(:reviewed) { SubstackQuotation.create!(quotation: 'Hilarious.', platform: 'none', topics: %w[advice]) }
    let!(:untopiced) { SubstackQuotation.create!(quotation: 'Spat my coffee.', platform: 'none') }

    before { render_inline described_class.new(quotations: SubstackQuotation.with_places.by_position.to_a) }

    it 'links the number to its own page' do
      link = page.find("a.rd-quote__num[href='/reviews/#{reviewed.id}']")
      expect(link.text).to eq '#1'
      expect(link['aria-label']).to eq 'Review #1 on its own page'
    end

    it { expect(page).to have_css 'blockquote p', text: /\A#1: “Hilarious\.”/ }
    it { expect(page).to have_css 'blockquote p', exact_text: '#2: “Spat my coffee.”' }
    it { expect(page).to have_css 'span.rd-quote__num', exact_text: '#2' }

    it 'can cut short only the quotation with a page to read the rest on' do
      expect(page.all('p[data-clamp-target="quote"] .rd-quote__words').map(&:text)).to eq ['Hilarious.']
    end

    it 'ends a cut quotation with a link to the rest, hidden until it is cut' do
      link = page.find('p[data-clamp-target="quote"] .rd-quote__more[hidden] a', visible: :all)
      expect([link[:href], link['aria-label']]).to eq ["/reviews/#{reviewed.id}", 'Read more of review #1 on its own page']
    end
  end

  context 'with none' do
    before { render_inline described_class.new(quotations: []) }

    it { expect(page).to have_no_css '.rd-quotes' }
  end
end
