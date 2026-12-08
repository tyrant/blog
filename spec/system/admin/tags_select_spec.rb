# frozen_string_literal: true

require 'rails_helper'

RSpec.describe 'Tags Select2', type: :system do
  let!(:site) { create :site }
  let!(:layout) { create :layout, site: site }
  let!(:blog_post) { create :post, site: site, layout: layout }
  let!(:tag) { Tag.create!(name: 'writing') }

  let(:chips) { '.tags-widget .select2-selection__choice' }

  def search_tags(text)
    find('.tags-widget .select2-selection').click
    find('.tags-widget .select2-search__field').send_keys(text)
  end

  before do
    allow(Substack::TagMirror).to receive(:assign)
    page.driver.browser.manage.window.resize_to(1280, 800)
    sign_in_admin_in_browser
    visit "http://#{Capybara.server_host}:#{Capybara.server_port}/admin/sites/#{site.id}/blog-posts/#{blog_post.id}/edit"
  end

  it 'enhances the tags multi-select with Select2' do
    expect(page).to have_css('.tags-widget .select2-container', wait: 4)
  end

  it 'offers the existing tags as Select2 options' do
    find('.tags-widget .select2-selection').click
    expect(page).to have_css('.select2-results__option', text: 'writing', wait: 4)
  end

  it 'offers a tag created after the page loaded' do
    Tag.create!(name: 'whimsy')
    find('.tags-widget .select2-selection').click
    expect(page).to have_css('.select2-results__option', text: 'whimsy', wait: 4)
  end

  context 'when picking a match with Enter' do
    before do
      Tag.create!(name: 'whimsy')
      search_tags('wri')
      expect(page).to have_css('.select2-results__option--highlighted', text: 'writing', wait: 4)
      find('.tags-widget .select2-search__field').send_keys(:enter)
    end

    it { expect(page).to have_css(chips, text: 'writing', wait: 4) }

    it 'empties the search box' do
      within('.tags-widget') { expect(page).to have_field(type: 'search', with: '', wait: 4) }
    end

    it 'leaves the chosen tag out of the list' do
      expect(page).to have_css('.select2-results__option', text: 'whimsy', wait: 4) and
        expect(page).to have_no_css('.select2-results__option', text: 'writing')
    end
  end

  context 'when the typed text only partly matches a tag' do
    before { search_tags('wr') }

    it 'offers to create it after the matches' do
      expect(page).to have_css('.select2-results__option:last-child', text: 'Create tag “wr”', wait: 4)
    end

    it 'highlights the match first' do
      expect(page).to have_css('.select2-results__option--highlighted', text: 'writing', wait: 4)
    end
  end

  it 'does not offer to create a tag that exists, whatever its case' do
    search_tags('WRITING')
    expect(page).to have_css('.select2-results__option', text: 'writing', wait: 4) and
      expect(page).to have_no_css('.select2-results__option', text: 'Create tag')
  end

  context 'when creating a tag with Enter' do
    before do
      search_tags('comedy')
      expect(page).to have_css('.select2-results__option--highlighted', text: 'Create tag “comedy”', wait: 4)
    end

    context 'with a new name' do
      before do
        find('.tags-widget .select2-search__field').send_keys(:enter)
        expect(page).to have_css(chips, text: 'comedy', wait: 4)
      end

      it { expect(Tag.exists?(name: 'comedy')).to be true }

      it 'assigns it to the post on save' do
        click_button 'Update Post'
        expect(page).to have_content('Blog Post updated', wait: 4) and
          expect(blog_post.reload.tags.map(&:name)).to eq ['comedy']
      end
    end

    context 'when the name was taken since the list loaded' do
      before do
        Tag.create!(name: 'Comedy')
        find('.tags-widget .select2-search__field').send_keys(:enter)
      end

      it 'says why' do
        expect(page).to have_css('.js-tags-error', text: 'Couldn’t create tag “comedy”: Name has already been taken', wait: 4)
      end
    end
  end

  context 'when picking tags out of alphabetical order' do
    before do
      Tag.create!(name: 'Advice')
      search_tags('writ')
      expect(page).to have_css('.select2-results__option--highlighted', text: 'writing', wait: 4)
      find('.tags-widget .select2-search__field').send_keys(:enter)
      find('.tags-widget .select2-search__field').send_keys('Advi')
      expect(page).to have_css('.select2-results__option--highlighted', text: 'Advice', wait: 4)
      find('.tags-widget .select2-search__field').send_keys(:enter)
    end

    it 'lists the chosen tags alphabetically' do
      expect(page).to have_css(chips, count: 2, wait: 4) and
        expect(all(chips).map { _1.text.delete("×").strip }).to eq %w[Advice writing]
    end
  end
end
