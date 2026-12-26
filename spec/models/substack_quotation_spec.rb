# frozen_string_literal: true

require 'rails_helper'

RSpec.describe SubstackQuotation do
  describe 'associations' do
    it { is_expected.to belong_to(:substack_user).optional }
  end

  describe 'validations' do
    it { expect(described_class.new).to_not be_valid }
    it { expect(described_class.new(quotation: 'q', comment_url: 'u')).to be_valid }
    it { expect(described_class.new(quotation: 'q')).to_not be_valid }
    it { expect(described_class.new(comment_url: 'u')).to_not be_valid }
    it { expect(described_class.new(quotation: 'q', platform: 'medium')).to be_valid }
    it { expect(described_class.new(quotation: 'q', platform: 'none')).to be_valid }
    it { expect(described_class.new(quotation: 'q', platform: 'myspace')).to_not be_valid }
    it { expect(described_class.new(quotation: 'q', platform: 'none', topics: %w[novels advice])).to be_valid }
    it { expect(described_class.new(quotation: 'q', platform: 'none', topics: %w[cats])).to_not be_valid }
    it { expect(described_class.new(topics: ['', 'novels', 'novels']).tap(&:valid?).topics).to eq ['novels'] }
  end

  describe 'author details' do
    let(:substack_user) { SubstackUser.new(name: 'Kathy', handle: 'kathy', photo_url: 'https://s3/k.jpg') }

    context 'from the Substack user' do
      subject(:quotation) { described_class.new(substack_user: substack_user) }

      it { expect(quotation.author_display_name).to eq 'Kathy' }
      it { expect(quotation.author_profile_url).to eq 'https://substack.com/@kathy' }
      it { expect(quotation.author_photo_url).to eq 'https://s3/k.jpg' }
      it { expect(quotation.platform_name).to eq 'Substack' }
    end

    context 'typed in' do
      subject(:quotation) do
        described_class.new(platform: 'none', substack_user: substack_user, author_name: 'Sarah',
                            author_url: 'https://sarah.example', author_image_url: 'https://sarah.example/me.jpg')
      end

      it { expect(quotation.author_display_name).to eq 'Sarah' }
      it { expect(quotation.author_profile_url).to eq 'https://sarah.example' }
      it { expect(quotation.author_photo_url).to eq 'https://sarah.example/me.jpg' }
      it { expect(quotation.platform_name).to be_nil }
    end
  end

  describe 'Substack-only scopes' do
    before do
      described_class.create!(quotation: 'On Substack', comment_url: 'https://x/comment/1', post_url: 'https://x/p/1')
      described_class.create!(quotation: 'On Medium', platform: 'medium', comment_url: 'https://medium.com/r/1',
                              post_url: 'https://medium.com/p/1')
      described_class.create!(quotation: 'Offline', platform: 'none', post_url: 'https://mikeyclarke.co.nz/x')
    end

    it { expect(described_class.featurable.map(&:quotation)).to eq ['On Substack'] }
    it { expect(described_class.sample_excluding(nil, 10).map(&:quotation)).to eq ['On Substack'] }
    it { expect(described_class.sample_excluding(nil, 10, scope: described_class.all).map(&:quotation)).to eq ['On Substack'] }

    it 'lists every quotation on the Substack Reviews pages, whatever its platform' do
      expect(described_class.on_substack_reviews_pages.map(&:quotation)).to eq ['On Substack', 'On Medium', 'Offline']
    end
  end

  describe 'position' do
    def quote = described_class.create!(quotation: 'q', comment_url: "https://x/comment/#{SecureRandom.hex(4)}")

    it 'appends new records to the end' do
      a = quote
      b = quote
      expect(b.position).to eq a.position + 1
    end

    it '.by_position orders by the stored position' do
      a = quote
      b = quote
      a.update!(position: 5)
      b.update!(position: 2)
      expect(described_class.by_position.to_a).to eq [b, a]
    end
  end

  describe '.reorder!' do
    let!(:records) { Array.new(3) { |i| described_class.create!(quotation: "q#{i}", comment_url: "https://x/comment/#{i}") } }

    it 'assigns positions matching the given id order' do
      described_class.reorder!([records[2].id, records[0].id, records[1].id])
      expect(described_class.by_position.to_a).to eq [records[2], records[0], records[1]]
    end

    it 'positions the ids contiguously from 0' do
      described_class.reorder!([records[2].id, records[0].id, records[1].id])
      expect([records[2], records[0], records[1]].map { |r| r.reload.position }).to eq [0, 1, 2]
    end
  end

  describe '.move!' do
    let!(:records) { Array.new(4) { |i| described_class.create!(quotation: "q#{i}", comment_url: "https://x/comment/#{i}") } }

    it 'moves a quotation down, shifting the ones in between up' do
      described_class.move!(records[0].id, 2)
      expect(described_class.by_position.to_a).to eq [records[1], records[2], records[0], records[3]]
    end

    it 'moves a quotation up, shifting the ones in between down' do
      described_class.move!(records[3].id, 1)
      expect(described_class.by_position.to_a).to eq [records[0], records[3], records[1], records[2]]
    end

    it 'clamps an index past the end' do
      described_class.move!(records[0].id, 99)
      expect(described_class.by_position.last).to eq records[0]
    end

    it 'closes gaps in the positions' do
      records[3].update!(position: 50)
      described_class.move!(records[0].id, 1)
      expect(described_class.by_position.pluck(:position)).to eq [0, 1, 2, 3]
    end

    it 'raises for an unknown quotation' do
      expect { described_class.move!(0, 0) }.to raise_error ActiveRecord::RecordNotFound
    end
  end

  describe '.search' do
    let(:eva) { create :substack_user, name: 'Eva Example', handle: 'evahandle' }
    let!(:by_text) { described_class.create!(quotation: 'a marvellous romp', comment_url: 'https://x/comment/1') }
    let!(:by_title) { described_class.create!(quotation: 'x', comment_url: 'https://x/comment/2', post_title: 'Shite Advice') }
    let!(:by_author) { described_class.create!(quotation: 'y', comment_url: 'https://x/comment/3', substack_user: eva) }

    it 'matches the quotation text, case-insensitively' do
      expect(described_class.search('MARVELLOUS').to_a).to eq [by_text]
    end

    it 'matches the post title' do
      expect(described_class.search('shite').to_a).to eq [by_title]
    end

    it 'matches the author name' do
      expect(described_class.search('eva ex').to_a).to eq [by_author]
    end

    it 'matches the author handle' do
      expect(described_class.search('evahandle').to_a).to eq [by_author]
    end

    it 'requires every word to match somewhere' do
      expect(described_class.search('romp advice').to_a).to eq []
    end

    it 'matches words across different fields' do
      by_title.update!(substack_user: eva)
      expect(described_class.search('advice eva').to_a).to eq [by_title]
    end

    it 'matches the position number' do
      expect(described_class.search('2').to_a).to eq [by_title]
    end

    it 'numbers positions by the full order, not the raw position column' do
      by_text.destroy!
      expect(described_class.search('1').to_a).to eq [by_title]
    end

    it 'requires a position number alongside other words to match the same quotation' do
      expect(described_class.search('3 shite').to_a).to eq []
    end

    it 'treats a number too big for an integer as plain text' do
      expect(described_class.search('99999999999999999999').to_a).to eq []
    end

    it 'treats LIKE wildcards literally' do
      expect(described_class.search('%').to_a).to eq []
    end

    it 'returns everything for a blank term' do
      expect(described_class.search('  ').count).to eq 3
    end
  end

  describe '.sorted_by' do
    let!(:eva_one) do
      described_class.create!(quotation: 'a', comment_url: 'https://x/comment/a', created_at: 2.days.ago, updated_at: 1.day.ago,
                              substack_user: create(:substack_user, name: 'Eva'), notes: [{ 'url' => '1' }])
    end
    let!(:bob_two) do
      described_class.create!(quotation: 'b', comment_url: 'https://x/comment/b', created_at: 3.days.ago, updated_at: 3.days.ago,
                              substack_user: create(:substack_user, name: 'bob'), notes: [{ 'url' => '2' }, { 'url' => '3' }])
    end
    let!(:nobody) do
      described_class.create!(quotation: 'c', comment_url: 'https://x/comment/c', created_at: 1.day.ago, updated_at: 2.days.ago)
    end

    def sorted(sort, dir) = described_class.sorted_by(sort, dir).to_a

    it { expect(sorted('position', 'asc')).to eq [eva_one, bob_two, nobody] }
    it { expect(sorted('position', 'desc')).to eq [nobody, bob_two, eva_one] }
    it { expect(sorted('created_at', 'asc')).to eq [bob_two, eva_one, nobody] }
    it { expect(sorted('created_at', 'desc')).to eq [nobody, eva_one, bob_two] }
    it { expect(sorted('updated_at', 'asc')).to eq [bob_two, nobody, eva_one] }
    it { expect(sorted('updated_at', 'desc')).to eq [eva_one, nobody, bob_two] }
    it { expect(sorted('reposts', 'desc')).to eq [bob_two, eva_one, nobody] }

    it 'sorts authors case-insensitively' do
      expect(sorted('author', 'asc')).to eq [bob_two, eva_one, nobody]
    end

    it 'sorts quotations without an author last either way' do
      expect(sorted('author', 'desc')).to eq [eva_one, bob_two, nobody]
    end

    it 'breaks ties by the manual order' do
      nobody.update!(notes: [{ 'url' => '4' }])
      expect(sorted('reposts', 'asc')).to eq [eva_one, nobody, bob_two]
    end

    it 'falls back to the manual order for an unknown sort' do
      expect(sorted('bogus', 'sideways')).to eq [eva_one, bob_two, nobody]
    end

    it 'combines with a search on the author' do
      expect(described_class.search('eva').sorted_by('author', 'asc').to_a).to eq [eva_one]
    end
  end

  describe '.grouped_by' do
    def quote(text, **attributes)
      described_class.create!(quotation: text, comment_url: "https://x/comment/#{text}", **attributes)
    end

    def grouped(group, *direction)
      described_class.grouped_by(group, *direction).sorted_by('position', 'desc')
    end

    let(:eva) { create :substack_user, name: 'Eva' }

    before do
      quote('a', substack_user: eva, post_id: 7, post_title: 'Zebras', post_url: 'https://x/p/z')
      quote('b')
      quote('c', substack_user: create(:substack_user, name: 'bob'), post_title: 'Apples', post_url: 'https://x/p/a')
      quote('d', platform: 'medium', author_name: 'eva', post_id: 7, post_title: 'Zebras, renamed', post_url: 'https://y/p/z')
    end

    it { expect(grouped('author').map(&:quotation)).to eq %w[c d a b] }
    it { expect(grouped('author', 'desc').map(&:quotation)).to eq %w[d a c b] }
    it { expect(grouped('author').map(&:group_size)).to eq [1, 2, 2, 1] }
    it { expect(grouped('author').to_a.last.group_label).to be_nil }
    it { expect(grouped('post').map(&:quotation)).to eq %w[c d a b] }
    it { expect(grouped('post').map(&:group_label)).to eq ['Apples', 'Zebras', 'Zebras', nil] }
    it { expect(grouped('bogus').map(&:quotation)).to eq %w[d c b a] }
    it { expect(described_class.search('eva').grouped_by('post').map(&:quotation)).to eq %w[a d] }

    it 'heads an author with no name by their handle' do
      quote('e', substack_user: create(:substack_user, name: nil, handle: 'aaron'))
      expect(grouped('author').first.group_label).to eq '@aaron'
    end
  end

  describe '.about_post' do
    subject(:texts) { described_class.about_post(post).map(&:quotation) }

    let(:site) { create :site }
    let(:post) { create :post, site: site, layout: create(:layout, site: site) }

    def quote(text, **attributes)
      described_class.create!(quotation: text, comment_url: "https://x/comment/#{text}", **attributes)
    end

    before do
      create :categorization, category: create(:category, label: 'Substack', site: site), categorized: post,
                              url: 'https://mikeyclarke.substack.com/p/lemonade', data: { id: 7 }
      create :categorization, category: create(:category, label: 'Medium', site: site), categorized: post,
                              url: 'https://mikey-clarke.medium.com/lemonade'
    end

    it 'matches the Substack id, even under an old link' do
      quote('a', post_id: 7, post_url: 'https://mikeyclarke.substack.com/p/old-name')
      expect(texts).to eq ['a']
    end

    it 'matches a link to a copy, whatever its query or trailing slash' do
      quote('a', post_url: 'https://mikeyclarke.substack.com/p/lemonade/?utm_source=x')
      quote('b', platform: 'medium', post_url: 'https://mikey-clarke.medium.com/lemonade#top')
      expect(texts).to eq %w[a b]
    end

    it 'matches a link to the post on this site' do
      quote('a', platform: 'none', post_url: "https:#{post.url}")
      expect(texts).to eq ['a']
    end

    it 'leaves out other posts, and quotations about none' do
      quote('a', post_id: 8, post_url: 'https://mikeyclarke.substack.com/p/lemonade-again')
      quote('b')
      expect(texts).to be_empty
    end

    it 'leaves out Mikey himself' do
      quote('a', post_id: 7, substack_user: create(:substack_user, handle: SiteLinks::SUBSTACK_HANDLE))
      expect(texts).to be_empty
    end
  end

  describe '#order_index' do
    let!(:records) { Array.new(3) { |i| described_class.create!(quotation: "q#{i}", comment_url: "https://x/comment/#{i}") } }

    it 'is the 0-based index in the manual order' do
      described_class.move!(records[2].id, 0)
      expect(records[0].reload.order_index).to eq 1
    end
  end

  describe '.previewable' do
    it 'returns only quotations flagged previewable' do
      flagged = described_class.create!(quotation: 'a', comment_url: 'https://x/comment/a', previewable: true)
      described_class.create!(quotation: 'b', comment_url: 'https://x/comment/b', previewable: false)
      expect(described_class.previewable.to_a).to eq [flagged]
    end
  end

  describe '#share' do
    it { expect(described_class.new).to be_share }
  end

  describe '.shareable' do
    it 'returns only quotations still marked to share' do
      shared = described_class.create!(quotation: 'a', comment_url: 'https://x/comment/a')
      described_class.create!(quotation: 'b', comment_url: 'https://x/comment/b', share: false)
      expect(described_class.shareable.to_a).to eq [shared]
    end
  end

  describe '.for_carousel' do
    subject(:texts) { described_class.for_carousel(10).map(&:quotation) }

    def quote(text, author: create(:substack_user), share: true, topics: [])
      described_class.create!(quotation: text, comment_url: "https://x/comment/#{text.parameterize[0, 40]}",
                              post_title: 'P', post_url: 'https://x/p/1', substack_user: author, share: share,
                              topics: topics)
    end

    before do
      quote('From a reader')
      quote('From nobody in particular', author: nil)
      quote('Not to be shared', share: false)
      quote('From Mikey himself', author: create(:substack_user, handle: SiteLinks::SUBSTACK_HANDLE))
      quote('Far too long without a page of its own ' * 10)
    end

    it { expect(texts).to match_array ['From a reader', 'From nobody in particular'] }

    it 'keeps a long one with a page of its own, for the carousel to cut short' do
      long = quote('Long but on the Reviews pages ' * 15, topics: %w[advice])
      expect(texts).to include long.quotation
    end

    it 'narrows them to a topic' do
      described_class.create!(quotation: 'On the novels', platform: 'none', topics: %w[novels])
      expect(described_class.for_carousel(10, topic: 'novels').map(&:quotation)).to eq ['On the novels']
    end

    it 'numbers each by its place in the whole manual order' do
      places = described_class.for_carousel(10).to_h { |quotation| [quotation.quotation, quotation.place] }
      expect(places).to eq('From a reader' => 1, 'From nobody in particular' => 2)
    end
  end

  describe '#place' do
    it 'is nil unless loaded with places' do
      expect(described_class.create!(quotation: 'a', platform: 'none').place).to be_nil
    end
  end

  describe '#on_reviews_pages?' do
    def quote(topics, author: nil)
      described_class.new(quotation: 'a', platform: 'none', topics: topics, substack_user: author)
    end

    it { expect(quote(%w[advice])).to be_on_reviews_pages }
    it { expect(quote([])).not_to be_on_reviews_pages }
    it { expect(quote(%w[advice], author: SubstackUser.new(handle: SiteLinks::SUBSTACK_HANDLE))).not_to be_on_reviews_pages }
  end

  describe '.for_reviews_page' do
    subject(:texts) { described_class.for_reviews_page('advice').map(&:quotation) }

    def quote(text, position, author: create(:substack_user), share: true, topics: %w[advice])
      described_class.create!(quotation: text, comment_url: "https://x/comment/#{text.parameterize}", post_title: 'P',
                              post_url: 'https://x/p/1', substack_user: author, share: share, position: position,
                              topics: topics)
    end

    before do
      quote('Second', 2)
      quote('First', 1)
      quote('Not shared', 3, share: false)
      quote('Mine', 4, author: create(:substack_user, handle: SiteLinks::SUBSTACK_HANDLE))
      quote('On a novel', 5, topics: %w[novels])
      quote('On both', 6, topics: %w[novels advice])
      described_class.create!(quotation: 'Offline', platform: 'none', topics: %w[advice], position: 7)
    end

    it { expect(texts).to eq ['First', 'Second', 'Not shared', 'On both', 'Offline'] }
    it { expect(described_class.for_reviews_page('novels').map(&:quotation)).to eq ['On a novel', 'On both'] }

    context 'with a quotation on no topic' do
      before { quote('Untagged', 8, topics: []) }

      it { expect(described_class.on_reviews_pages.map(&:quotation)).to_not include 'Untagged', 'Mine' }
      it { expect(described_class.on_reviews_pages.map(&:quotation)).to include 'First', 'Offline' }
    end

    describe '#reviews_spot' do
      subject(:spot) { described_class.find_by!(quotation: 'Not shared').reviews_spot('advice') }

      it { expect(spot.previous.quotation).to eq 'Second' }
      it { expect(spot.next.quotation).to eq 'On both' }
      it { expect(spot.index).to eq 2 }
      it { expect(described_class.find_by!(quotation: 'First').reviews_spot('advice').previous).to be_nil }
    end

    describe 'stepping through the order' do
      let(:second) { described_class.find_by!(quotation: 'Second') }

      it { expect(described_class.for_reviews_page('advice').placed_before(second).map(&:quotation)).to eq ['First'] }
      it { expect(described_class.for_reviews_page('advice').placed_after(second).map(&:quotation)).to eq ['Not shared', 'On both', 'Offline'] }
    end
  end

  describe '.about_part' do
    subject(:texts) { described_class.about_part(BookPart.find('superb')).map(&:quotation) }

    let(:part_two) { '/the-sex-commandos-thwart-the-third-vaginal-apocalypse/part-two-the-soviet-sluts-superb' }

    before do
      described_class.create!(quotation: 'Full link', platform: 'none', topics: %w[novels], post_url: "https://mikeyclarke.co.nz#{part_two}")
      described_class.create!(quotation: 'Trailing slash', platform: 'none', topics: %w[novels], post_url: "http://localhost:3000#{part_two}/")
      described_class.create!(quotation: 'Not tagged novels', platform: 'none', topics: %w[advice], post_url: "https://mikeyclarke.co.nz#{part_two}")
      described_class.create!(quotation: 'Another part', platform: 'none', topics: %w[novels], post_url: "https://mikeyclarke.co.nz#{part_two.sub('two-the-soviet-sluts-superb', 'one-the-knights-of-raw-phwoar')}")
    end

    it { expect(texts).to eq ['Full link', 'Trailing slash'] }
    it { expect(described_class.about_part(BookPart.all.last)).to be_empty }
  end

  describe '.sample_excluding' do
    def quote(text, post_url, author: create(:substack_user))
      described_class.create!(quotation: text, comment_url: "https://x/comment/#{text.parameterize}",
                              post_title: 'P', post_url: post_url, substack_user: author)
    end

    it 'excludes quotations on the given post' do
      quote('alpha', 'https://x/p/self')
      quote('beta', 'https://x/p/other')
      expect(described_class.sample_excluding('https://x/p/self', 10).map(&:post_url)).to eq(['https://x/p/other'])
    end

    it 'dedupes by quote text, so the same one never appears twice' do
      quote('same', 'https://x/p/1')
      quote('same', 'https://x/p/2')
      quote('different', 'https://x/p/3')
      texts = described_class.sample_excluding(nil, 10).map(&:quotation)
      expect(texts.count { |t| t == 'same' }).to eq 1
    end

    it 'skips quotations missing a post url' do
      quote('ok', 'https://x/p/1')
      described_class.create!(quotation: 'nourl', comment_url: 'https://x/comment/nourl', post_url: nil)
      expect(described_class.sample_excluding(nil, 10).map(&:quotation)).to eq(['ok'])
    end

    it 'includes quotations missing an author' do
      quote('has-post', 'https://x/p/1', author: nil)
      expect(described_class.sample_excluding(nil, 10).map(&:quotation)).to eq(['has-post'])
    end

    it 'returns at most count' do
      3.times { |i| quote("q#{i}", "https://x/p/#{i}") }
      expect(described_class.sample_excluding(nil, 2).size).to eq 2
    end

    it 'samples from a given scope instead of featurable' do
      quote('not-previewable', 'https://x/p/1')
      described_class.create!(quotation: 'previewable', comment_url: 'https://x/comment/previewable', previewable: true)
      texts = described_class.sample_excluding(nil, 10, scope: described_class.previewable).map(&:quotation)
      expect(texts).to eq ['previewable']
    end

    it 'leaves out unshared quotations' do
      quote('shared', 'https://x/p/1')
      quote('kept back', 'https://x/p/2').update!(share: false)
      expect(described_class.sample_excluding(nil, 10).map(&:quotation)).to eq ['shared']
    end

    it 'leaves out unshared quotations from a given scope too' do
      described_class.create!(quotation: 'kept back', comment_url: 'https://x/comment/k', previewable: true, share: false)
      expect(described_class.sample_excluding(nil, 10, scope: described_class.previewable)).to be_empty
    end
  end

  describe '#populate_from_substack!' do
    subject(:quotation) { described_class.new(quotation: 'blurb', comment_url: 'https://x/comment/5') }

    let(:client) { instance_double(Substack::Client) }

    before do
      allow(client).to receive(:get_note).with('5').and_return('item' => {
        'comment' => { 'name' => 'Bob', 'handle' => 'bob', 'user_id' => 99 },
        'post' => { 'title' => 'A Post', 'canonical_url' => 'https://x/p/a',
                    'cover_image' => 'https://cdn/cover.jpg', 'id' => 77 }
      })
    end

    let(:populated) { quotation.tap { |q| q.populate_from_substack!(client: client) } }

    it 'fills post fields from the comment' do
      expect(populated).to have_attributes(
        post_url: 'https://x/p/a', post_title: 'A Post', post_image_url: 'https://cdn/cover.jpg', post_id: 77
      )
    end

    it { expect(populated.substack_user).to have_attributes(user_id: 99, handle: 'bob', name: 'Bob') }

    context 'when the commenter is already known' do
      let!(:known) { create :substack_user, user_id: 99, handle: 'bob', name: 'Old Bob' }

      it { expect(populated.substack_user).to eq known }
    end
  end

  describe '#populate_post_from_substack!' do
    subject(:quotation) do
      described_class.new(quotation: 'blurb', comment_url: 'https://x/comment/5', post_url: 'https://x/p/a',
                          post_title: 'Stale Title', post_image_url: 'https://cdn/stale.jpg')
    end

    let(:client) { instance_double(Substack::Client) }

    context 'a post with a cover image' do
      before do
        allow(client).to receive(:get_post).with('https://x/p/a')
          .and_return('title' => 'Fresh Title', 'cover_image' => 'https://cdn/fresh.jpg', 'id' => 55)
      end

      it 'fills title, image and id from the post itself' do
        quotation.populate_post_from_substack!(client: client)
        expect(quotation).to have_attributes(post_title: 'Fresh Title',
                                             post_image_url: 'https://cdn/fresh.jpg', post_id: 55)
      end
    end

    context 'a post with no cover image' do
      before { allow(client).to receive(:get_post).and_return('title' => 'Fresh Title') }

      it 'falls back to the emoji thumbnail' do
        quotation.populate_post_from_substack!(client: client)
        expect(quotation.post_image_url).to eq Substack::PostMetadata::FALLBACK_IMAGE_URL
      end
    end
  end

  describe '#clear_post_metadata' do
    subject(:quotation) do
      described_class.new(quotation: 'blurb', comment_url: 'https://x/comment/5', post_url: '',
                          post_title: 'A Post', post_image_url: 'https://cdn/cover.jpg', post_id: 77)
    end

    before { quotation.clear_post_metadata }

    it { expect(quotation.post_title).to be_nil }
    it { expect(quotation.post_image_url).to be_nil }
    it { expect(quotation.post_id).to be_nil }
  end
end
