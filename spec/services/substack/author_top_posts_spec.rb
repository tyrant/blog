# frozen_string_literal: true

require 'rails_helper'

RSpec.describe Substack::AuthorTopPosts do
  subject(:posts) { described_class.fetch(user, client: client) }

  let(:client) { instance_double(Substack::Client) }
  let(:user) { create :substack_user, handle: 'eva', user_id: 7 }

  def post(slug, byline: 7, type: 'newsletter', url: "https://eva.substack.com/p/#{slug}")
    { 'canonical_url' => url, 'title' => slug.capitalize, 'type' => type, 'publishedBylines' => [{ 'id' => byline }] }
  end

  before do
    allow(client).to receive(:public_profile_by_handle).with('eva')
      .and_return('id' => 7, 'primaryPublication' => { 'subdomain' => 'evawrites' })
  end

  context 'with a publication' do
    before do
      allow(client).to receive(:top_posts).with('evawrites').and_return(
        'posts' => [post('guest', byline: 99), post('chat', type: 'thread'), post('odd', url: 'http://x/p/odd'),
                    *Array.new(11) { |i| post("p#{i + 1}") }]
      )
    end

    it 'keeps the first ten of their own posts, in Substack’s order' do
      expect(posts.size).to eq 10
      expect(posts.first).to eq('url' => 'https://eva.substack.com/p/p1', 'title' => 'P1')
      expect(posts.last['url']).to eq 'https://eva.substack.com/p/p10'
    end
  end

  context 'when the archive comes back as a bare list' do
    before { allow(client).to receive(:top_posts).and_return([post('solo')]) }

    it { expect(posts.map { it['url'] }).to eq ['https://eva.substack.com/p/solo'] }
  end

  context 'without a publication' do
    before { allow(client).to receive(:public_profile_by_handle).and_return('id' => 7, 'primaryPublication' => nil) }

    it { expect(posts).to eq [] }
  end
end
