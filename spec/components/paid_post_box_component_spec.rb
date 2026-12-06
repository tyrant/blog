# frozen_string_literal: true

require 'rails_helper'

RSpec.describe PaidPostBoxComponent, type: :component do
  include ViewComponent::TestHelpers

  let(:post) { instance_double(Comfy::Blog::Post, substack_url: substack, patreon_url: nil, medium_url: medium) }
  let(:substack) { 'https://mikeyclarke.substack.com/p/x' }
  let(:medium) { 'https://mikey-clarke.medium.com/x' }

  before { render_inline described_class.new(post: post) }

  it { expect(page).to have_css '.rd-unlock__options li', count: 2 }
  it { expect(page).to have_link href: substack }
  it { expect(page).to have_css '.rd-unlock__options small', text: 'Medium membership' }

  context 'without any copies yet' do
    let(:substack) { nil }
    let(:medium) { nil }

    it { expect(page).to have_link 'Subscribe on Substack', href: SiteLinks.substack_subscribe }
  end
end
