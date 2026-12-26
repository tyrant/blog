# frozen_string_literal: true

require 'rails_helper'

RSpec.describe Substack::NavSyncer do
  let(:config) { SubstackSyncConfig.instance }
  let(:client) { instance_double(Substack::Client) }

  subject(:sync) { described_class.execute(client: client, config: config) }

  def group(id: 'group', title: 'Reviews', rank: 1)
    { 'id' => id, 'is_group' => true, 'link_title' => title, 'parent_id' => nil, 'sibling_rank' => rank }
  end

  def item(id, post_id, title: nil, slug: nil, parent: 'group', rank: 0)
    { 'id' => id, 'post_id' => post_id, 'link_title' => title, 'post' => (slug ? { 'slug' => slug } : nil),
      'is_group' => false, 'parent_id' => parent, 'sibling_rank' => rank }
  end

  def url(slug) = "https://mikeyclarke.substack.com/p/#{slug}"

  def nav(*items)
    allow(client).to receive(:navigation_bar_items).and_return(items)
  end

  let(:page_one)   { item('a', 111, title: 'Reviews Page 1', slug: 'reviews', rank: 0) }
  let(:page_two)   { item('b', 222, title: '2', slug: 'reviews-page-2', rank: 1) }
  let(:page_three) { item('c', 333, title: '3', slug: 'reviews-page-3', rank: 2) }
  let(:writes) { %i[create_nav_item create_nav_group update_nav_item move_nav_item_to_group delete_nav_item reorder_nav_items] }

  before do
    config.update!(reviews_draft_id: 111, reviews_extra_draft_ids: [222, 333],
                   publication_host: 'mikeyclarke.substack.com')
    allow(client).to receive_messages(create_nav_group: { 'id' => 'new-group' }, update_nav_item: {},
                                      move_nav_item_to_group: {}, delete_nav_item: {}, reorder_nav_items: {})
    allow(client).to receive(:create_nav_item) { |link_title:, **| { 'id' => "new-#{link_title}" } }
    # Every configured page counts unless an example says otherwise.
    allow(config).to receive(:reviews_listed_page_count) { config.reviews_page_ids.size }
  end

  context 'when the dropdown is already right' do
    # As Substack lists them: by rank, whatever the parent.
    before { nav(item('section', nil, parent: nil), page_one, page_two, group, page_three) }

    it 'changes nothing' do
      sync
      writes.each { |write| expect(client).to_not have_received(write) }
    end

    it { expect(sync).to eq [] }
  end

  describe 'counting pages' do
    before { nav(group, page_one, page_two, page_three) }

    it 'leaves out pages past the count the page lists show' do
      described_class.execute(client: client, config: config, page_count: 2)
      expect(client).to have_received(:delete_nav_item).once.with('c')
    end

    it 'counts as the config does by default' do
      allow(config).to receive(:reviews_listed_page_count).and_return(1)
      sync
      expect(client).to have_received(:delete_nav_item).with('b')
      expect(client).to have_received(:delete_nav_item).with('c')
    end
  end

  describe 'finding the dropdown' do
    it 'creates it when there is none, and fills it' do
      nav
      sync
      expect(client).to have_received(:create_nav_group).with(title: 'Reviews')
      expect(client).to have_received(:create_nav_item).exactly(3).times.with(hash_including(parent_id: 'new-group'))
    end

    it 'uses an empty one titled Reviews' do
      nav(group)
      sync
      expect(client).to_not have_received(:create_nav_group)
      expect(client).to have_received(:create_nav_item).exactly(3).times.with(hash_including(parent_id: 'group'))
    end

    it 'knows a renamed one by the pages in it' do
      nav(group(title: 'Praise'), page_one, page_two, page_three)
      sync
      writes.each { |write| expect(client).to_not have_received(write) }
    end

    it 'ignores other dropdowns' do
      nav(group(id: 'other', title: 'Novels'), item('x', 555, title: 'Part 1', parent: 'other'))
      sync
      expect(client).to have_received(:create_nav_group)
    end
  end

  describe 'creating missing sub-items' do
    before { nav(group, page_one) }

    it 'creates a bare-numbered sub-item for each page 2+ without one' do
      sync
      expect(client).to have_received(:create_nav_item).with(link_title: '2', link_url: url('reviews-page-2'), parent_id: 'group')
      expect(client).to have_received(:create_nav_item).with(link_title: '3', link_url: url('reviews-page-3'), parent_id: 'group')
    end

    it 'orders them after the ones already there' do
      sync
      expect(client).to have_received(:reorder_nav_items).with(%w[a new-2 new-3])
    end

    it { expect(sync).to eq [222, 333] }

    it 'labels page 1 "Reviews Page 1" at the /p/reviews slug' do
      config.update!(reviews_extra_draft_ids: [])
      nav(group)
      sync
      expect(client).to have_received(:create_nav_item).with(link_title: 'Reviews Page 1', link_url: url('reviews'), parent_id: 'group')
    end
  end

  describe 'pages left outside the dropdown' do
    before do
      nav(item('a', 111, title: 'Reviews Page 1', slug: 'reviews', parent: nil), page_two, page_three, group)
      sync
    end

    it { expect(client).to have_received(:move_nav_item_to_group).once.with('a', 'group') }
    it { expect(client).to have_received(:reorder_nav_items).with(%w[a b c]) }
    it { expect(client).to_not have_received(:create_nav_item) }
  end

  describe 'retitling' do
    before do
      nav(group, page_one, item('b', 222, title: 'Reviews Page 2', slug: 'reviews-page-2', rank: 1), page_three)
      sync
    end

    it { expect(client).to have_received(:update_nav_item).once.with('b', link_title: '2', link_url: url('reviews-page-2')) }
    it { expect(client).to_not have_received(:delete_nav_item) }
    it { expect(client).to_not have_received(:create_nav_item) }
  end

  describe 'pruning stale items' do
    it 'deletes a Reviews item whose post is no longer a page' do
      nav(group, page_one, page_two, page_three, item('gone', 999, title: '4', slug: 'reviews-page-4', rank: 3))
      sync
      expect(client).to have_received(:delete_nav_item).once.with('gone')
    end

    it 'never deletes a non-Reviews item, in the dropdown or out' do
      nav(group, item('about', 556, title: 'About', slug: 'about', rank: -1), page_one, page_two, page_three,
          item('shop', 555, title: 'Merch', slug: 'merch', parent: nil))
      sync
      expect(client).to_not have_received(:delete_nav_item)
    end
  end

  describe 'repeats of a page' do
    it 'keeps one in the dropdown' do
      nav(group, item('dup', 333, title: '3', rank: 0), item('dup2', 333, title: '3', rank: 0), page_one, page_two, page_three)
      sync
      expect(client).to have_received(:delete_nav_item).twice
      expect(client).to have_received(:reorder_nav_items).with(%w[a b dup])
    end

    it 'leaves one outside the dropdown alone' do
      nav(group, item('mine', 111, title: 'Praise', parent: nil), page_one, page_two, page_three)
      sync
      writes.each { |write| expect(client).to_not have_received(write) }
    end
  end

  it 'knows a page by its link when Substack has no post for it' do
    nav(group, page_one, page_two, item('c', nil, title: '3', rank: 2).merge('link_url' => url('reviews-page-3')))
    sync
    writes.each { |write| expect(client).to_not have_received(write) }
  end

  describe 'reordering' do
    it 'puts the pages in order, after anything else in the dropdown, leaving the top level out' do
      nav(item('shop', 555, title: 'Merch', slug: 'merch', parent: nil), group,
          item('b', 222, title: '2', rank: 0), item('c', 333, title: '3', rank: 1),
          item('about', 556, title: 'About', rank: 2), item('a', 111, title: 'Reviews Page 1', rank: 3))
      sync
      expect(client).to have_received(:reorder_nav_items).once.with(%w[about a b c])
    end
  end

  describe 'eliding the middle pages' do
    let(:ids) { (1..20).map { |n| n * 1000 } }

    before { config.update!(reviews_draft_id: ids.first, reviews_extra_draft_ids: ids.drop(1)) }

    it 'creates sub-items for only the first and last three, with ellipses bridging the gap' do
      nav(group)
      titles = []
      allow(client).to receive(:create_nav_item) { |link_title:, **| titles << link_title and { 'id' => link_title } }
      sync
      expect(titles).to eq ['Reviews Page 1', '2', '3...', '...18', '19', '20']
    end

    it 'shows every page without ellipses at six pages or fewer' do
      config.update!(reviews_extra_draft_ids: ids[1, 5])
      nav(group)
      sync
      expect(client).to have_received(:create_nav_item).exactly(6).times
      expect(client).to have_received(:create_nav_item).with(hash_including(link_title: '3'))
      expect(client).to have_received(:create_nav_item).with(hash_including(link_title: '4'))
    end

    context 'when a page has been added' do
      before do
        nav(group, item('a', 1000, title: 'Reviews Page 1', rank: 0), item('b', 2000, title: '2', rank: 1),
            item('c', 3000, title: '3...', rank: 2), item('q', 17_000, title: '...17', rank: 3),
            item('r', 18_000, title: '18', rank: 4), item('s', 19_000, title: '19', rank: 5))
        sync
      end

      it { expect(client).to have_received(:delete_nav_item).once.with('q') }
      it { expect(client).to have_received(:update_nav_item).once.with('r', link_title: '...18', link_url: url('reviews-page-18')) }
      it { expect(client).to have_received(:create_nav_item).once.with(link_title: '20', link_url: url('reviews-page-20'), parent_id: 'group') }
      it { expect(client).to have_received(:reorder_nav_items).with(%w[a b c r s new-20]) }
    end
  end

  context 'when the current nav cannot be read' do
    before { allow(client).to receive(:navigation_bar_items).and_raise(Substack::Client::Error, 'blocked') }

    it 'changes nothing rather than risk duplicating items' do
      expect { sync }.to raise_error(Substack::Client::Error)
      writes.each { |write| expect(client).to_not have_received(write) }
    end
  end

  context 'without a configured reviews page' do
    before { config.update!(reviews_draft_id: nil) }

    it 'does nothing' do
      expect(client).to_not receive(:navigation_bar_items)
      sync
    end
  end
end
