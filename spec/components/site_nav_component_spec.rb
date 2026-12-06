# frozen_string_literal: true

require 'rails_helper'

RSpec.describe SiteNavComponent, type: :component do
  include ViewComponent::TestHelpers

  let(:links) do
    [RedesignHelper::SiteLink.new(label: 'Books', path: '/books', current: false),
     RedesignHelper::SiteLink.new(label: 'Blog', path: '/blog', current: true)]
  end
  let(:join_items) do
    [RedesignHelper::JoinItem.new(label: 'New posts by email', note: 'Free, on Substack', url: 'https://example.substack.com/subscribe', external: true),
     RedesignHelper::JoinItem.new(label: 'Part 1 of the novel', note: 'Free ebook by email', url: '/landing', external: false)]
  end

  before { render_inline described_class.new(links: links, join_items: join_items) }

  it { expect(page).to have_css '.rd-nav__links a', count: 2 }
  it { expect(page).to have_css '.rd-nav__links a[aria-current="page"]', text: 'Blog' }
  it { expect(page).to have_css '.rd-join__item', count: 2, visible: :all }
  it { expect(page).to have_css '.rd-join__item[target="_blank"][rel="noopener"]', text: 'New posts by email', visible: :all }
  it { expect(page).to have_css '.rd-join__item[href="/landing"]:not([target])', visible: :all }
  it { expect(page).to have_css 'button[data-action="reading-settings#toggle"]', text: 'Aa' }
  it { expect(page).to have_css '.rd-menu__drawer a', count: 2, visible: :all }
end
