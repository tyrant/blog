# frozen_string_literal: true

require 'rails_helper'

RSpec.describe QuotationBylineComponent, type: :component do
  include ViewComponent::TestHelpers

  before { render_inline described_class.new(quotation: quotation) }

  context 'with a Substack commenter who has a photo' do
    let(:user) do
      SubstackUser.new(name: 'Kathy', handle: 'kathy',
                       photo_url: 'https://substack-post-media.s3.amazonaws.com/public/images/k_480x480.jpeg')
    end
    let(:quotation) { SubstackQuotation.new(substack_user: user, comment_url: 'https://substack.com/@kathy/note/c-1') }

    it { expect(page).to have_link 'Kathy', href: 'https://substack.com/@kathy' }
    it { expect(page).to have_link 'Substack ↗', href: 'https://substack.com/@kathy/note/c-1' }

    it 'asks Substack’s image CDN for a small copy of the photo' do
      expect(page).to have_css 'img.rd-avatar[src^="https://substackcdn.com/image/fetch/w_96,h_96,c_fill"]'
    end
  end

  context 'with a photo already on Substack’s image CDN at full size' do
    let(:original) { 'https://substack-post-media.s3.amazonaws.com/public/images/k_1254x1254.png' }
    let(:user) do
      SubstackUser.new(name: 'Kathy', handle: 'kathy',
                       photo_url: "https://substackcdn.com/image/fetch/$s_!x0g7!,f_auto,q_auto:good,fl_progressive:steep/#{CGI.escape(original)}")
    end
    let(:quotation) { SubstackQuotation.new(substack_user: user, comment_url: 'https://substack.com/@kathy/note/c-1') }

    it 'asks for a small copy instead' do
      expect(page).to have_css "img.rd-avatar[src='https://substackcdn.com/image/fetch/w_96,h_96,c_fill,f_auto,q_auto:good/#{CGI.escape(original)}']"
    end
  end

  context 'with a typed-in author and what it’s about' do
    let(:quotation) do
      SubstackQuotation.new(platform: 'none', author_name: 'Sarah Jane Barnett', author_url: 'https://sarahjanebarnett.net/',
                            author_image_url: 'https://images.squarespace-cdn.com/x/SJB.jpg',
                            post_title: 'Part 1: The Knights of Raw Phwoar', post_url: 'https://mikeyclarke.co.nz/part-1')
    end

    it { expect(page).to have_link 'Sarah Jane Barnett', href: 'https://sarahjanebarnett.net/' }
    it { expect(page).to have_link 'Part 1: The Knights of Raw Phwoar', href: 'https://mikeyclarke.co.nz/part-1' }
    it { expect(page).to have_css 'img.rd-avatar[src="https://images.squarespace-cdn.com/x/SJB.jpg?format=100w"]' }
  end

  context 'with a named author without a photo' do
    let(:quotation) { SubstackQuotation.new(platform: 'medium', author_name: 'zoë', comment_url: 'https://medium.com/r/1') }

    it { expect(page).to have_css '.rd-avatar--initial', text: 'Z' }
    it { expect(page).to have_link 'Medium ↗', href: 'https://medium.com/r/1' }
  end

  context 'with nobody in particular' do
    let(:quotation) { SubstackQuotation.new(platform: 'none') }

    it { expect(page).to have_css '.rd-byline__name', text: 'A reader' }
    it { expect(page).to have_css 'img.rd-avatar--anon' }
    it { expect(page).to have_no_css '.rd-byline__source' }
  end
end
