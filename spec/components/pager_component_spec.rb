# frozen_string_literal: true

require 'rails_helper'

RSpec.describe PagerComponent, type: :component do
  include ViewComponent::TestHelpers

  describe '#pages' do
    it { expect(described_class.new(current: 1, total: 3).pages).to eq [1, 2, 3] }
    it { expect(described_class.new(current: 5, total: 28).pages).to eq [1, :gap, 4, 5, 6, :gap, 28] }
    it { expect(described_class.new(current: 1, total: 28).pages).to eq [1, 2, :gap, 28] }
  end

  context 'when rendered mid-way with a topic and search' do
    before { render_inline described_class.new(current: 5, total: 28, params: { category: 'Whimsy', q: 'cats' }) }

    it { expect(page).to have_css 'a[aria-current="page"]', text: '5' }
    it { expect(page).to have_css 'a[aria-label="Page 28"][href="/blog?category=Whimsy&page=28&q=cats"]' }
    it { expect(page).to have_css 'a[aria-label="Page 1"][href="/blog?category=Whimsy&q=cats"]' }
    it { expect(page).to have_css 'a[rel="prev"]' }
    it { expect(page).to have_css 'a[rel="next"]' }
  end

  context 'when rendered for another list' do
    before do
      render_inline described_class.new(current: 2, total: 3, params: { type: 'novels' }, route: :reviews_page_path,
                                        labels: %w[Previous Next])
    end

    it { expect(page).to have_css 'a[rel="prev"][href="/reviews?type=novels"]', text: 'Previous' }
    it { expect(page).to have_css 'a[rel="next"][href="/reviews?page=3&type=novels"]', text: 'Next' }
  end

  context 'with a single page' do
    before { render_inline described_class.new(current: 1, total: 1) }

    it { expect(page).to have_no_css '.rd-pager' }
  end
end
