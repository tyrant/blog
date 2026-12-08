# frozen_string_literal: true

require 'rails_helper'

RSpec.describe 'HomeController', type: :request do
  let!(:site) { create :site }
  let!(:layout) { create :layout, site: site }
  let!(:nsfw_tag) { Tag.create!(name: 'NSFW') }
  let!(:safe_post) { create :post, site: site, layout: layout, published_at: 1.day.ago, custom_title: 'A wholesome post' }
  let!(:nsfw_post) do
    create(:post, site: site, layout: layout, published_at: 2.days.ago, custom_title: 'A naughty post').tap do |post|
      BlogPostTag.without_mirror { post.tags << nsfw_tag }
    end
  end
  let!(:quotation) do
    SubstackQuotation.create!(quotation: 'Hilarious stuff.', comment_url: 'https://x/comment/1', post_title: 'P',
                              post_url: 'https://x/p/1', substack_user: create(:substack_user, name: 'Kathy'))
  end

  describe 'GET /' do
    context 'as a visitor' do
      before { get '/' }

      it { expect(response).to have_http_status :success }
      it { expect(response.body).to include 'A wholesome post' }
    end

    context 'as the admin previewing the redesign' do
      before do
        admin_headers
        get '/'
      end

      it { expect(response).to have_http_status :success }
      it { expect(response.body).to include 'A wholesome post' }
      it { expect(response.body).to include 'A naughty post' }
      it { expect(response.body).to include 'The Knights of Raw Phwoar' }
      it { expect(response.body).to include 'Hilarious stuff.' }
    end

    context 'as the admin hiding NSFW posts' do
      before do
        admin_headers
        cookies[:banish_nsfw_completely] = 'true'
        get '/'
      end

      it { expect(response.body).to_not include 'A naughty post' }
    end
  end
end
