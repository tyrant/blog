# frozen_string_literal: true

require 'rails_helper'

RSpec.describe 'Post pages in the redesign preview', type: :request do
  let!(:site) { create :site }
  let!(:layout) { create :layout, site: site }
  let!(:older_post) do
    create :post, site: site, layout: layout, published_at: 3.days.ago, custom_title: 'An older post', custom_slug: 'older'
  end
  let!(:post) do
    create :post, site: site, layout: layout, published_at: 2.days.ago, custom_title: 'Lemonade advice', custom_slug: 'lemonade'
  end
  let(:content) { '<p>Free bit.</p>' }
  let(:path) { "/blog/#{post.year}/#{post.month}/lemonade" }

  def categorize(label, url)
    create :categorization, category: create(:category, label: label, site: site), categorized: post, url: url
  end

  before do
    post.update_column(:content_cache, content)
    categorize('Substack', 'https://mikeyclarke.substack.com/p/lemonade')
  end

  context 'as a visitor' do
    before { get path }

    it { expect(response.body).to include 'rd-post__title' }
    it { expect(response.body).to include 'Free bit.' }
    it { expect(response.body).to_not include 'View in Admin' }
  end

  context 'with reader quotations' do
    before do
      SubstackQuotation.create!(quotation: 'Spat my coffee.', platform: 'none', topics: %w[advice])
      get path
    end

    it 'links the panel to all the advice reviews' do
      link = Nokogiri::HTML(response.body).at_css('.rd-qband a.rd-quotes__all')
      expect([link.text.squish, link['href']]).to eq ['All advice reviews ›', '/reviews?type=advice']
    end
  end

  context 'as the admin' do
    before do
      admin_headers
      get path
    end

    it { expect(response.body).to include 'rd-post__title' }
    it { expect(response.body).to include 'Free bit.' }
    it { expect(response.body).to include 'Get the next one by email' }
    it { expect(response.body).to include 'An older post' }
    it { expect(response.body).to match(%r{<a class="rd-postnav__link"[^>]*>\s*<span class="rd-thumb">}) }
    it { expect(response.body).to include 'Nothing newer yet' }
    it { expect(response.body).to include 'Comment on Substack' }
    it { expect(response.body).to include 'Read it free' }
  end

  context 'as the admin, on a paid post' do
    let(:content) { '<p>Free bit.</p><hr class="paywall"><p>Secret bit.</p>' }

    before do
      categorize('Medium', 'https://mikey-clarke.medium.com/lemonade')
      admin_headers
      get path
    end

    it { expect(response.body).to include 'The rest is for paying readers' }
    it { expect(response.body).to_not include 'Secret bit.' }
    it { expect(response.body).to include 'href="https://mikey-clarke.medium.com/lemonade"' }
    it { expect(response.body).to_not include 'Get the next one by email' }
  end
end
