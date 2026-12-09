# frozen_string_literal: true

require 'rails_helper'

RSpec.describe 'ReviewsController', type: :request do
  let!(:site) { create :site }
  let!(:layout) { create :layout, site: site }

  let(:html) { Nokogiri::HTML(response.body) }

  def substack_quote(text, topics: %w[advice], author: create(:substack_user, name: 'Kathy'), **attrs)
    SubstackQuotation.create!(quotation: text, comment_url: "https://x.substack.com/p/1/comment/#{text.parameterize}",
                              post_title: 'A post', post_url: 'https://x.substack.com/p/1', substack_user: author,
                              topics: topics, **attrs)
  end

  def novel_quote(text, **attrs)
    SubstackQuotation.create!(quotation: text, platform: 'none', topics: %w[novels], author_name: 'Sarah Jane Barnett',
                              post_title: 'Part 1: The Knights of Raw Phwoar', **attrs)
  end

  describe 'GET /reviews' do
    let!(:coffee) { substack_quote('Spat my coffee.') }
    let!(:witty) { novel_quote('Witty, inventive.') }

    before { get '/reviews' }

    it { expect(response).to have_http_status :success }
    it { expect(html.css('h2.rd-sec').map(&:text)).to eq ['On the novels', 'From readers'] }
    it { expect(html.css('.rd-reviews').first.text).to include 'Witty, inventive.', 'Sarah Jane Barnett' }
    it { expect(html.css('.rd-reviews').last.text).to include 'Spat my coffee.' }
    it { expect(html.at_css(%(.rd-reviews a.rd-reviews__link[href="/reviews/#{witty.id}"]))).to be_present }
    it { expect(html.at_css(%(.rd-reviews a.rd-reviews__link[href="/reviews/#{coffee.id}"]))).to be_present }
    it { expect(html.at_css('nav.rd-filter a[aria-current="page"]').text).to eq 'All' }
    it { expect(html.at_css('a[href="/reviews?type=advice"].rd-btn')).to be_nil }

    context 'with more on a topic than the page previews' do
      before do
        stub_const('ReviewsController::PREVIEW_COUNT', 1)
        substack_quote('Snorted my tea.')
        get '/reviews'
      end

      it { expect(html.css('.rd-reviews').last.css('li').size).to eq 1 }
      it { expect(html.at_css('a[href="/reviews?type=advice"].rd-btn').text).to include 'All 2 reviews from readers' }
    end
  end

  describe 'GET /reviews?type=' do
    before do
      stub_const('ReviewsController::PER_PAGE', 2)
      %w[One Two Three].each_with_index { |text, i| substack_quote(text, position: i) }
      novel_quote('Witty, inventive.', position: 9)
    end

    context 'with a topic' do
      before { get '/reviews', params: { type: 'advice' } }

      it { expect(html.at_css('h1').text).to eq 'From readers' }
      it { expect(html.css('.rd-reviews blockquote').map(&:text)).to eq %w[One Two] }
      it { expect(response.body).to_not include 'Witty, inventive.' }
      it { expect(html.at_css('.rd-archive__count').text.squish).to eq '1–2 of 3 reviews from readers' }
      it { expect(html.at_css('nav.rd-filter a[aria-current="page"]').text).to eq 'From readers' }
      it { expect(html.at_css('.rd-pager a[rel="next"]')['href']).to eq '/reviews?page=2&type=advice' }
    end

    context 'on its second page' do
      before { get '/reviews', params: { type: 'advice', page: 2 } }

      it { expect(html.css('.rd-reviews blockquote').map(&:text)).to eq %w[Three] }
      it { expect(html.at_css('.rd-pager a[rel="prev"]')['href']).to eq '/reviews?type=advice' }
    end

    context 'past its last page' do
      before { get '/reviews', params: { type: 'advice', page: 7 } }

      it { expect(response).to redirect_to '/reviews?type=advice' }
    end

    context 'with an unknown topic' do
      before { get '/reviews', params: { type: 'gossip' } }

      it { expect(response).to redirect_to '/reviews' }
    end
  end

  describe 'GET /reviews/:id' do
    let!(:first) { substack_quote('First.', position: 1) }
    let!(:middle) { substack_quote("Spat my coffee.\n\nThen laughed.", position: 2) }
    let!(:last) { substack_quote('Last.', position: 3) }

    before { novel_quote('Witty, inventive.', position: 4) }

    context 'for a reader quotation' do
      before { get "/reviews/#{middle.id}" }

      it { expect(response).to have_http_status :success }
      it { expect(html.at_css('h1').text).to eq 'What Kathy said' }
      it { expect(html.css('.rd-review-solo blockquote p').map(&:text)).to eq ['Spat my coffee.', 'Then laughed.'] }
      it { expect(html.at_css('.rd-review-solo .rd-byline__source a')['href']).to eq middle.comment_url }
      it { expect(html.at_css('.rd-review-solo__about a')['href']).to eq 'https://x.substack.com/p/1' }
      it { expect(html.at_css(%(a[rel="prev"]))['href']).to eq "/reviews/#{first.id}" }
      it { expect(html.at_css(%(a[rel="next"]))['href']).to eq "/reviews/#{last.id}" }
      it { expect(html.at_css(%(a[rel="next"]))['data-turbo-frame']).to be_nil }
      it { expect(html.at_css('.rd-crumbs').text.squish).to eq 'Reviews › From readers' }
      it { expect(html.at_css('meta[name="description"]')['content']).to eq 'Spat my coffee. Then laughed.' }
      it { expect(html.at_css('link[rel="canonical"]')['href']).to eq "http://www.example.com/reviews/#{middle.id}" }
      it { expect(html.at_css('title').text).to eq 'What Kathy said · Reviews · Mikey Clarke' }
    end

    context 'when the post it was left on is on the site too' do
      let(:post) { create :post, site: site, layout: layout, published_at: 1.day.ago, custom_title: 'A post' }

      before do
        create :categorization, category: create(:category, label: 'Substack', site: site), categorized: post,
                                url: 'https://x.substack.com/p/1'
        get "/reviews/#{middle.id}"
      end

      it { expect(html.at_css('.rd-review-solo__about a')['href']).to eq "/blog/#{post.year}/#{post.month}/#{post.slug}" }
    end

    context 'at the start of its topic' do
      before { get "/reviews/#{first.id}" }

      it { expect(html.at_css('a[rel="prev"]')).to be_nil }
      it { expect(html.at_css('.rd-review-steps').text).to include 'All reviews from readers' }
    end

    context 'for a quotation from nowhere online' do
      let(:witty) { SubstackQuotation.find_by!(quotation: 'Witty, inventive.') }

      before { get "/reviews/#{witty.id}" }

      it { expect(html.at_css('h1').text).to eq 'What Sarah Jane Barnett said' }
      it { expect(html.at_css('.rd-byline__source').text).to include 'Part 1: The Knights of Raw Phwoar' }
      it { expect(html.at_css('.rd-review-solo__about')).to be_nil }
    end

    context 'for a quotation on no topic' do
      let(:untagged) { substack_quote('Untagged.', topics: []) }

      it 'is not found' do
        get "/reviews/#{untagged.id}"
        expect(response).to have_http_status :not_found
      end
    end

    context "for Mikey's own words" do
      let(:own) { substack_quote('Mine.', author: create(:substack_user, handle: SiteLinks::SUBSTACK_HANDLE)) }

      it 'is not found' do
        get "/reviews/#{own.id}"
        expect(response).to have_http_status :not_found
      end
    end
  end
end
