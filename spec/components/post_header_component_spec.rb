# frozen_string_literal: true

require 'rails_helper'

RSpec.describe PostHeaderComponent, type: :component do
  include ViewComponent::TestHelpers

  let!(:site) { create :site }
  let!(:layout) { create :layout, site: site }
  let(:post) { create :post, site: site, layout: layout, custom_title: 'Lemonade advice' }
  let(:content) { '<p>Free.</p>' }
  let(:admin) { false }

  before do
    post.update_column(:content_cache, content)
    render_inline described_class.new(post: Comfy::Blog::Post.includes(:tags).find(post.id), nsfw_mode: 'blur', admin: admin)
  end

  it { expect(page).to have_css 'h1', text: 'Lemonade advice' }
  it { expect(page).to have_no_css '.rd-chip--paid' }
  it { expect(page).to have_no_link 'View in Admin' }

  context 'with a paid post' do
    let(:content) { '<p>Free.</p><hr class="paywall"><p>Paid.</p>' }

    it { expect(page).to have_css '.rd-chip--paid', text: 'Paid' }
  end

  context 'for the admin' do
    let(:admin) { true }

    it { expect(page).to have_link 'View in Admin' }
  end
end
