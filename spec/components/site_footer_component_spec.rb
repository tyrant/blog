# frozen_string_literal: true

require 'rails_helper'

RSpec.describe SiteFooterComponent, type: :component do
  include ViewComponent::TestHelpers

  before { render_inline described_class.new }

  it { expect(page).to have_link 'Substack: Sexyverse Advice', href: SiteLinks::SUBSTACK }
  it { expect(page).to have_link 'Medium', href: SiteLinks::MEDIUM }
  it { expect(page).to have_link 'Patreon', href: 'https://www.patreon.com/c/sexyverseadvice' }
  it { expect(page).to have_css 'button[data-reading-settings-target="opener"]', text: 'Reading settings' }
end
