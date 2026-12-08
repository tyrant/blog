# frozen_string_literal: true

require 'rails_helper'

RSpec.describe 'Novel pages in the redesign preview', type: :request do
  let!(:site) { create :site }
  let!(:layout) { create :layout, site: site }
  let(:series) { '/the-sex-commandos-thwart-the-third-vaginal-apocalypse' }

  before do
    admin_headers
    SubstackQuotation.create!(quotation: 'A total blast to read!', platform: 'none', topics: %w[novels],
                              author_name: 'Sarah Jane Barnett', post_title: 'Part 2: The Soviet Sluts Superb',
                              post_url: "https://mikeyclarke.co.nz#{series}/part-two-the-soviet-sluts-superb/")
  end

  describe 'the series page' do
    before { get series }

    it { expect(response.body).to include 'rd-parts' }
    it { expect(response.body).to include 'What people say' }
    it { expect(response.body).to include 'A total blast to read!' }
  end

  describe 'a part waiting to go back into stores' do
    before { get "#{series}/part-two-the-soviet-sluts-superb" }

    it { expect(response.body).to include 'The Soviet Sluts Superb' }
    it { expect(response.body).to include 'Back in stores soon' }
    it { expect(response.body).to include 'Tell me when it’s back' }
    it { expect(response.body).to include 'Charlie instead falls in love' }
    it { expect(response.body).to include 'A total blast to read!' }
    it { expect(response.body).to_not include 'B0CNXPRP6R' }
  end

  describe 'the free part' do
    before { get "#{series}/part-one-the-knights-of-raw-phwoar" }

    it { expect(response.body).to include 'Read it free' }
    it { expect(response.body).to_not include 'A total blast to read!' }
    it { expect(response.body).to_not include 'Tell me when it’s back' }
  end

  describe 'a part back in stores' do
    before do
      part = BookPart.find('superb')
      allow(part).to receive(:shops).and_return(amazon: 'https://www.amazon.com/dp/NEW', apple: 'https://books.apple.com/x')
      get "#{series}/part-two-the-soviet-sluts-superb"
    end

    it { expect(response.body).to include 'Buy the ebook' }
    it { expect(response.body).to include 'href="https://www.amazon.com/dp/NEW"' }
    it { expect(response.body).to include 'Out now' }
  end
end
