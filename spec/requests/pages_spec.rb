# frozen_string_literal: true

require 'rails_helper'

RSpec.describe 'PagesController', type: :request do
  let!(:site) { create :site }
  let!(:layout) { create :layout, site: site }

  %w[/about /press /newsletter /reviews /faq].each do |path|
    describe "GET #{path}" do
      context 'as a visitor' do
        before { get path }

        it { expect(response).to have_http_status :success }
      end

      context 'as the admin' do
        before do
          admin_headers
          get path
        end

        it { expect(response).to have_http_status :success }
      end
    end
  end

  describe 'GET /about' do
    before do
      admin_headers
      get '/about'
    end

    it { expect(response.body).to include 'the windiest city in the world' }
    it { expect(response.body).to include 'mailto:omg@sexyverse.email' }
  end

  describe 'GET /press' do
    before do
      SubstackQuotation.create!(quotation: 'Witty, inventive.', platform: 'none', topics: %w[novels], author_name: 'Sarah Jane Barnett',
                                post_url: 'https://mikeyclarke.co.nz/the-sex-commandos-thwart-the-third-vaginal-apocalypse/part-one-the-knights-of-raw-phwoar')
      admin_headers
      get '/press'
    end

    it { expect(response.body).to include '“Witty, inventive.” <span>· Sarah Jane Barnett</span>' }

    it { expect(response.body).to include 'Short bio' }
    it { expect(response.body).to include 'Download the cover (JPG)' }
  end

  describe 'GET /newsletter' do
    before do
      admin_headers
      get '/newsletter'
    end

    it { expect(response.body).to include 'href="https://mikeyclarke.substack.com/subscribe"' }
    it { expect(response.body).to include 'href="https://www.patreon.com/c/sexyverseadvice"' }
  end

  describe 'GET /reviews' do
    before do
      SubstackQuotation.create!(quotation: 'Spat my coffee.', comment_url: 'https://x/comment/1', post_title: 'P',
                                post_url: 'https://x/p/1', substack_user: create(:substack_user, name: 'Kathy'),
                                topics: %w[advice])
      SubstackQuotation.create!(quotation: 'Witty, inventive.', platform: 'none', topics: %w[novels],
                                author_name: 'Sarah Jane Barnett', post_title: 'Part 1: The Knights of Raw Phwoar')
      get '/reviews'
    end

    it { expect(response.body).to include 'Spat my coffee.' }
    it { expect(response.body).to include 'Witty, inventive.' }
    it { expect(response.body).to include 'Sarah Jane Barnett' }
    it { expect(response.body.index('On the novels')).to be < response.body.index('Witty, inventive.') }
    it { expect(response.body.index('From readers')).to be < response.body.index('Spat my coffee.') }
    it { expect(response.body.index('Witty, inventive.')).to be < response.body.index('From readers') }
  end

  describe 'GET /contact and /privacy in the preview' do
    before { admin_headers }

    it 'shows the redesigned contact page' do
      get '/contact'
      expect(response.body).to include 'Say hi'
    end

    it 'shows the redesigned privacy page' do
      get '/privacy'
      expect(response.body).to include 'We collect personal information from you'
    end
  end
end
