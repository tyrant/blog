# frozen_string_literal: true

require 'rails_helper'

RSpec.describe 'Reading settings', type: :system do
  let!(:site) { create :site, identifier: 'reading-settings-site', hostname: 'reading-settings.localhost', path: '/', label: 'Reading Settings Site' }
  let!(:layout) { create :layout, site: site, identifier: 'default', label: 'Default Layout' }

  before do
    visit '/contact'
    click_button 'Aa'
  end

  it { expect(page).to have_css '#reading-settings h2', text: 'Reading settings' }

  context 'when choosing the dark theme' do
    before do
      within('#reading-settings') { click_button 'Dark' }
    end

    it { expect(page).to have_css 'html.dark' }

    context 'after a reload' do
      before { visit '/contact' }

      it { expect(page).to have_css 'html.redesign.dark' }
    end
  end

  context 'when turning on high contrast' do
    before do
      within('#reading-settings') { find('input[value="contrast"]').check }
    end

    it { expect(page).to have_css 'html.rs-contrast' }
  end

  context 'when pressing Escape' do
    before { find('body').send_keys :escape }

    it { expect(page).to have_no_css '#reading-settings' }
  end

  describe 'NSFW posts on the blog page' do
    let!(:nsfw_tag) { Tag.create!(name: 'NSFW') }
    let!(:safe_post) { create :post, site: site, layout: layout, published_at: 1.day.ago, custom_title: 'A wholesome post' }
    let!(:nsfw_post) do
      create(:post, site: site, layout: layout, published_at: 2.days.ago, custom_title: 'A naughty post').tap do |post|
        BlogPostTag.without_mirror { post.tags << nsfw_tag }
      end
    end

    def choose_nsfw(label)
      visit '/blog'
      click_button 'Aa'
      within('#reading-settings') { click_button label }
    end

    context 'by default' do
      before { visit '/blog' }

      it { expect(page).to have_content 'A naughty post' }
      it { expect(page).to have_css '.rd-nsfw', count: 1 }
    end

    context 'when choosing Hide' do
      before { choose_nsfw 'Hide' }

      it { expect(page).to have_no_content 'A naughty post' }
      it { expect(page).to have_content 'A wholesome post' }

      context 'after a reload' do
        before { visit '/blog' }

        it { expect(page).to have_no_content 'A naughty post' }
      end
    end

    context 'when choosing Show' do
      before { choose_nsfw 'Show' }

      it { expect(page).to have_content 'A naughty post' }
      it { expect(page).to have_no_css '.rd-nsfw' }
    end
  end
end
