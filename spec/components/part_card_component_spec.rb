# frozen_string_literal: true

require 'rails_helper'

RSpec.describe PartCardComponent, type: :component do
  include ViewComponent::TestHelpers

  before { render_inline described_class.new(part: part) }

  context 'with the free part' do
    let(:part) { BookPart.all.first }

    it { expect(page).to have_link 'Find out more', href: '/the-sex-commandos-thwart-the-third-vaginal-apocalypse/part-one-the-knights-of-raw-phwoar' }
    it { expect(page).to have_css 'a.rd-btn:not(.rd-btn--alt)', text: 'Find out more' }
    it { expect(page).to have_css '.rd-chip', text: 'Free' }
    it { expect(page).to have_css 'img[alt="Cover of Part 1: The Knights of Raw Phwoar"]' }
  end

  context 'with a part in stores' do
    let(:part) { BookPart.all.second }

    it { expect(page).to have_link 'Find out more', href: '/the-sex-commandos-thwart-the-third-vaginal-apocalypse/part-two-the-soviet-sluts-superb' }
    it { expect(page).to have_css '.rd-chip', text: 'Out now' }
  end

  context 'with a part waiting to go back into stores' do
    let(:part) { out_of_stores(BookPart.all.fourth) }

    it { expect(page).to have_link 'Find out more', href: '/the-sex-commandos-thwart-the-third-vaginal-apocalypse/part-four-the-praetorian-prostitutes' }
    it { expect(page).to have_css '.rd-chip', text: 'Back in stores soon' }
  end

  context 'with the part still to come' do
    let(:part) { BookPart.all.last }

    it { expect(page).to have_link 'Get notified', href: SiteLinks.substack_subscribe }
    it { expect(page).to have_css '.rd-part__cover--tbd', text: 'Part 5' }
  end
end
