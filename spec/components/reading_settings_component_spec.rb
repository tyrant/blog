# frozen_string_literal: true

require 'rails_helper'

RSpec.describe ReadingSettingsComponent, type: :component do
  include ViewComponent::TestHelpers

  let(:settings) { ReadingSettings.new(theme: 'dark', font: 'easy', scale: 1.2, flags: %w[roomy]) }

  before { render_inline described_class.new(settings: settings, nsfw_mode: 'hide') }

  it { expect(page).to have_css 'aside#reading-settings[hidden]', visible: :all }
  it { expect(page).to have_css 'button[data-setting="theme"][aria-pressed="true"]', text: 'Dark', visible: :all }
  it { expect(page).to have_css 'button[data-setting="font"][aria-pressed="true"]', text: 'Easy-read', visible: :all }
  it { expect(page).to have_css 'input[type="range"][value="1.2"]', visible: :all }
  it { expect(page).to have_css 'input[type="checkbox"][value="roomy"][checked]', visible: :all }
  it { expect(page).to have_css 'input[type="checkbox"][value="still"]:not([checked])', visible: :all }
  it { expect(page).to have_css 'button[data-action="reading-settings#nsfw"][aria-pressed="true"]', text: 'Hide', visible: :all }
end
