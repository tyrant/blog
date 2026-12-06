# frozen_string_literal: true

require 'rails_helper'

RSpec.describe RedesignHelper, type: :helper do
  describe '#nsfw_mode' do
    it { expect(helper.nsfw_mode('banish' => true, 'always' => true)).to eq 'hide' }
    it { expect(helper.nsfw_mode('banish' => false, 'always' => true)).to eq 'show' }
    it { expect(helper.nsfw_mode('banish' => false, 'always' => false)).to eq 'blur' }
  end

  describe '#join_menu_items' do
    subject(:labels) { helper.join_menu_items.map(&:label) }

    context 'without a Patreon page' do
      it { expect(labels).to eq ['New posts by email', 'Part 1 of the novel', 'Paid subscription'] }
    end

    context 'with a Patreon page' do
      before { stub_const('SiteLinks::PATREON', 'https://www.patreon.com/example') }

      it { expect(labels.last).to eq 'Patreon' }
    end
  end

  describe '#redesign_nav_links' do
    subject(:current) { helper.redesign_nav_links.select(&:current).map(&:label) }

    before { allow(helper.request).to receive(:path).and_return('/blog/2026/10/some-post') }

    it { expect(current).to eq ['Blog'] }
  end
end
