# frozen_string_literal: true

require 'rails_helper'

RSpec.describe 'Reading settings in the redesign preview', type: :system do
  let!(:site) { create :site, identifier: 'reading-settings-site', hostname: 'reading-settings.localhost', path: '/', label: 'Reading Settings Site' }
  let!(:layout) { create :layout, site: site, identifier: 'default', label: 'Default Layout', content: '{{ cms:page:content:rich_text }}' }

  before do
    sign_in_admin_in_browser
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
end
