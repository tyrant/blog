# frozen_string_literal: true

require 'rails_helper'

RSpec.describe 'The blog archive in the redesign preview', type: :request do
  let!(:site) { create :site }
  let!(:layout) { create :layout, site: site }
  let!(:whimsy) { Tag.create!(name: 'Whimsy') }
  let!(:nsfw) { Tag.create!(name: 'NSFW') }
  let!(:cat_post) do
    create(:post, site: site, layout: layout, published_at: 1.day.ago, custom_title: 'All about cats').tap do |post|
      BlogPostTag.without_mirror { post.tags << whimsy }
    end
  end
  let!(:dog_post) { create :post, site: site, layout: layout, published_at: 2.days.ago, custom_title: 'All about dogs' }
  let!(:naughty_post) do
    create(:post, site: site, layout: layout, published_at: 3.days.ago, custom_title: 'Naughty business').tap do |post|
      BlogPostTag.without_mirror { post.tags << nsfw }
    end
  end

  before { admin_headers }

  context 'with no filters' do
    before { get '/blog' }

    it { expect(response.body).to include 'All about cats' }
    it { expect(response.body).to include 'Naughty business' }
    it { expect(response.body).to include '1–3 of 3 posts' }
  end

  context 'asked for any format, as link previewers and some crawlers do' do
    before { get '/blog', headers: { 'Accept' => '*/*' } }

    it { expect(response.body).to include 'rd-archive' }
  end

  context 'as the RSS feed' do
    before { get '/blog.rss' }

    it { expect(response.media_type).to eq 'application/rss+xml' }
    it { expect(response.body).to include '<title>All about cats</title>' }
  end

  context 'with a topic' do
    before { get '/blog', params: { category: 'Whimsy' } }

    it { expect(response.body).to include 'All about cats' }
    it { expect(response.body).to_not include 'All about dogs' }
  end

  context 'with a search' do
    before { get '/blog', params: { q: 'dogs' } }

    it { expect(response.body).to include 'All about dogs' }
    it { expect(response.body).to_not include 'All about cats' }
  end

  context 'with a search for words in the text' do
    before do
      cat_post.update_column(:content_cache, '<p>Whiskers and purring.</p>')
      get '/blog', params: { q: 'whisker' }
    end

    it { expect(response.body).to include 'All about cats' }
    it { expect(response.body).to_not include 'All about dogs' }
  end

  context 'with a search that matches nothing' do
    before { get '/blog', params: { q: 'zebras' } }

    it { expect(response.body).to include 'No posts matching “zebras”' }
  end

  context 'with NSFW posts hidden' do
    before do
      cookies[:banish_nsfw_completely] = 'true'
      get '/blog'
    end

    it { expect(response.body).to_not include 'Naughty business' }
  end
end
