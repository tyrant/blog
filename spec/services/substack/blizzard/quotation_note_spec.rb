# frozen_string_literal: true

require 'rails_helper'

RSpec.describe Substack::Blizzard::QuotationNote do
  def quote(attrs = {})
    SubstackQuotation.new({ quotation: 'a blurb', post_title: 'Ch 1',
                            post_url: 'https://pub.substack.com/p/ch-1',
                            comment_url: 'https://pub.substack.com/p/ch-1/comment/42',
                            substack_user: create(:substack_user, name: 'Eva', handle: 'eva', user_id: 69847396) }.merge(attrs))
  end

  # The same compliment twice, so the title always reads CRACKING while the
  # thanks still has the two it needs.
  let(:config) do
    instance_double(SubstackSyncConfig, subtitle_variables: { 'compliment' => %w[cracking cracking], 'quantity' => ['bags'] })
  end

  # Every Reviews page exists unless an example says otherwise.
  let(:existing_pages) { 99 }

  before do
    allow(config).to receive(:review_url) { |number| "https://pub.substack.com/p/reviews#§#{number}" }
    allow(config).to receive(:reviews_page_size).and_return(2)
    allow(config).to receive(:reviews_listed_page_count) { |groups| [existing_pages, groups.size].min }
    allow(SubstackSyncConfig).to receive(:instance).and_return(config)
  end

  describe '.build' do
    subject(:doc) { described_class.build(quote) }

    it { expect(doc['type']).to eq 'doc' }
    it { expect(doc['attrs']).to eq('schemaVersion' => 'v1') }
    it { expect(doc['content'][0]).to eq described_class.title(quote) }
    it { expect(doc['content'][1]).to eq described_class.quote(quote) }
    it { expect(doc['content'][2]).to eq described_class.source(quote) }
    it { expect(doc['content'][3]).to eq described_class.attribution(quote) }
    it { expect(doc['content'][4]['type']).to eq 'paragraph' }

    describe 'for a quotation on the Reviews pages' do
      subject(:doc) { described_class.build(featured) }

      let!(:featured) { quote.tap(&:save!) }
      let!(:other) { quote.tap(&:save!) }

      it { expect(doc['content'][0]['content'][2]['text']).to eq ' review #1:' }
      it { expect(doc['content'][2]['content'][1].dig('marks', 0, 'attrs', 'href')).to eq 'https://pub.substack.com/p/reviews#§1' }
      it { expect(doc['content'][4]['content'][1]['text']).to eq '2' }
    end
  end

  describe '.title' do
    subject(:node) { described_class.title(quote) }

    it { expect(node['type']).to eq 'paragraph' }
    it { expect(node['content'][0]).to eq('type' => 'text', 'text' => 'Sexyverse Advice ', 'marks' => [{ 'type' => 'bold' }]) }
    it { expect(node['content'][1]).to eq('type' => 'text', 'text' => 'CRACKING', 'marks' => [{ 'type' => 'bold' }, { 'type' => 'italic' }]) }
    it { expect(node['content'][2]).to eq('type' => 'text', 'text' => ' review:', 'marks' => [{ 'type' => 'bold' }]) }

    describe 'when no compliment is configured' do
      before { allow(config).to receive(:subtitle_variables).and_return({}) }
      it { expect { node }.to raise_error(Substack::SubtitleTemplate::MissingVariables) }
    end

    describe 'when the quotation is on the Reviews pages' do
      subject(:node) { described_class.title(second) }

      let!(:first) { quote.tap(&:save!) }
      let!(:second) { quote.tap(&:save!) }
      let!(:third) { quote.tap(&:save!) }

      it { expect(node['content'][2]).to eq('type' => 'text', 'text' => ' review #2:', 'marks' => [{ 'type' => 'bold' }]) }
    end
  end

  describe '.reviews_standing' do
    let!(:first) { quote.tap(&:save!) }
    let!(:second) { quote.tap(&:save!) }
    let!(:blurb) { quote(platform: 'none', substack_user: nil, author_name: 'Sarah', post_url: nil).tap(&:save!) }

    it { expect(described_class.reviews_standing(first)).to eq [1, 3] }
    it { expect(described_class.reviews_standing(second)).to eq [2, 3] }

    it 'follows the manual Reviews order' do
      SubstackQuotation.move!(second.id, 0)
      expect(described_class.reviews_standing(second)).to eq [1, 3]
    end

    it 'counts every quotation, from Substack or not, so its number is the one the site gives it' do
      SubstackQuotation.move!(blurb.id, 0)
      expect(described_class.reviews_standing(first)).to eq [2, 3]
      expect(SubstackQuotation.with_places.find(first.id).place).to eq 2
    end

    it 'has no place for an unsaved quotation' do
      expect(described_class.reviews_standing(quote)).to eq [nil, 3]
    end

    context 'when the last page, holding the blurb, hasn’t been synced yet' do
      let(:existing_pages) { 1 }

      it('has no place for a quotation waiting for that page') { expect(described_class.reviews_standing(blurb)).to eq [nil, 2] }
      it('counts only the reviews on pages that exist') { expect(described_class.reviews_standing(first)).to eq [1, 2] }

      it 'links the waiting quotation’s 🔗 to its comment, not a page nobody can open' do
        expect(described_class.source(blurb.tap { it.update!(comment_url: 'https://x/comment/9') })['content'][1].dig('marks', 0, 'attrs', 'href'))
          .to eq 'https://x/comment/9'
      end
    end
  end

  describe '.quote' do
    subject(:node) { described_class.quote(quote) }

    it { expect(node['type']).to eq 'blockquote' }
    it { expect(node['content'][0]['type']).to eq 'paragraph' }
    it { expect(node['content'][0]['content'][0]).to eq('type' => 'text', 'text' => '"a blurb"', 'marks' => [{ 'type' => 'italic' }]) }
  end

  describe '.source' do
    subject(:node) { described_class.source(quote) }

    it { expect(node['type']).to eq 'paragraph' }
    it { expect(node['content'][0]).to eq('type' => 'text', 'text' => '🔗 — ') }
    it { expect(node['content'][1]).to eq('type' => 'text', 'text' => 'blargh-placeholder-text',
                                            'marks' => [{ 'type' => 'link', 'attrs' => { 'href' => 'https://pub.substack.com/p/ch-1/comment/42' } }]) }
    it { expect(node['content'][2]).to eq('type' => 'text', 'text' => '.') }

    describe 'when the quotation is on the Reviews pages' do
      subject(:node) { described_class.source(second) }

      let!(:first) { quote.tap(&:save!) }
      let!(:second) { quote.tap(&:save!) }

      it 'links the review on its Reviews page, not the comment' do
        expect(node['content'][1].dig('marks', 0, 'attrs', 'href')).to eq 'https://pub.substack.com/p/reviews#§2'
      end
    end
  end

  describe '.attribution' do
    subject(:node) { described_class.attribution(quote) }

    before { allow(described_class).to receive(:random_compliment).with(n: 2).and_return(%w[spiffy cracking]) }

    it { expect(node['type']).to eq 'paragraph' }
    it { expect(node['content']).to eq described_class.attribution_nodes(quote) }

    context "when the author's most popular posts are known" do
      subject(:node) { described_class.attribution(quote(substack_user: eva)) }

      let(:eva) do
        create(:substack_user, name: 'Eva', handle: 'eva', user_id: 69847396,
                               top_posts: [{ 'url' => 'https://eva.substack.com/p/one', 'title' => 'One' },
                                           { 'url' => 'https://eva.substack.com/p/two', 'title' => 'Two' }])
      end

      it 'sends them some love with one of those posts' do
        expect(node['content'][6]).to eq('type' => 'text', 'text' => ", do send them some love and/or check out their posts. Here's one you may like: ")
        expect(node['content'][7]['text']).to eq(node['content'][7].dig('marks', 0, 'attrs', 'href'))
        expect(node['content'][7]['text']).to be_in %w[https://eva.substack.com/p/one https://eva.substack.com/p/two]
        expect(node['content'].size).to eq 8
      end
    end
  end

  describe '.attribution_nodes' do
    subject(:nodes) { described_class.attribution_nodes(quote) }

    before { allow(described_class).to receive(:random_compliment).with(n: 2).and_return(%w[spiffy cracking]) }

    it { expect(nodes[0]).to eq('type' => 'text', 'text' => 'Bags of thanks to the ') }
    it { expect(nodes[1]).to eq('type' => 'text', 'text' => 'Most ', 'marks' => [{ 'type' => 'italic' }]) }
    it { expect(nodes[2]).to eq('type' => 'text', 'text' => 'Spiffy ') }
    it { expect(nodes[3]).to eq('type' => 'substack_mention',
                                 'attrs' => { 'id' => 69847396, 'label' => 'eva', 'mentionType' => 'user', 'url' => nil }) }
    it { expect(nodes[4]).to eq('type' => 'text', 'text' => ", they're ") }
    it { expect(nodes[5]).to eq('type' => 'text', 'text' => 'cracking', 'marks' => [{ 'type' => 'bold' }, { 'type' => 'italic' }]) }
    it { expect(nodes[6]).to eq('type' => 'text', 'text' => ", do check 'em out and/or send them some love.") }

    it 'is a flat list of nodes (a nested array makes Substack reject the whole Note)' do
      expect(nodes).to all(be_a(Hash))
    end

    it 'draws two distinct compliments from the configured list' do
      allow(described_class).to receive(:random_compliment).and_call_original
      allow(SubstackSyncConfig).to receive(:instance)
        .and_return(instance_double(SubstackSyncConfig, subtitle_variables: { 'compliment' => %w[spiffy cracking], 'quantity' => ['bags'] }))
      texts = nodes.map { |n| n['text'] }
      expect([[texts[2], texts[5]]]).to include(['Spiffy ', 'cracking']).or include(['Cracking ', 'spiffy'])
    end

    describe 'with the post schema\'s marks and a linked author (the Reviews pages)' do
      subject(:nodes) { described_class.attribution_nodes(quote, bold: 'strong', italic: 'em', author_node: { 'type' => 'text', 'text' => 'Eva' }) }

      it { expect(nodes[1]['marks']).to eq [{ 'type' => 'em' }] }
      it { expect(nodes[3]).to eq('type' => 'text', 'text' => 'Eva') }
      it { expect(nodes[5]['marks']).to eq [{ 'type' => 'strong' }, { 'type' => 'em' }] }
    end

    describe 'when no quantity is configured' do
      before { allow(config).to receive(:subtitle_variables).and_return('compliment' => %w[spiffy cracking]) }

      it 'raises rather than thank them with a blank' do
        expect { nodes }.to raise_error(Substack::SubtitleTemplate::MissingVariables, /0 “quantity” values; a quotation needs 1/)
      end
    end

    describe 'with a post to send them to' do
      subject(:nodes) do
        described_class.attribution_nodes(quote(substack_user: create(:substack_user, name: 'Eva', pronouns: 'she/her')),
                                          love_link: 'https://eva.substack.com/p/one')
      end

      it { expect(nodes[6]).to eq('type' => 'text', 'text' => ", do send her some love and/or check out her posts. Here's one you may like: ") }
      it { expect(nodes[7]).to eq('type' => 'text', 'text' => 'https://eva.substack.com/p/one',
                                   'marks' => [{ 'type' => 'link', 'attrs' => { 'href' => 'https://eva.substack.com/p/one' } }]) }
    end

    describe 'when the author is she/her' do
      subject(:nodes) { described_class.attribution_nodes(quote(substack_user: create(:substack_user, name: 'Eva', pronouns: 'she/her'))) }
      it { expect(nodes[4]).to eq('type' => 'text', 'text' => ", she's ") }
      it { expect(nodes[6]).to eq('type' => 'text', 'text' => ', do check her out and/or send her some love.') }
    end

    describe 'when the author is not on Substack' do
      subject(:nodes) do
        described_class.attribution_nodes(quote(platform: 'medium', substack_user: nil, author_name: 'Sarah', author_url: 'https://medium.com/@sarah'),
                                          author_node: { 'type' => 'text', 'text' => 'Sarah' }, love_link: 'https://x/p/one')
      end

      it 'thanks them without sending readers to check them out' do
        expect(nodes.map { it['text'] }.join).to eq "Bags of thanks to the Most Spiffy Sarah, they're cracking."
      end
    end

    describe 'when a Substack author has no profile link' do
      subject(:nodes) { described_class.attribution_nodes(quote(substack_user: create(:substack_user, name: 'Eva', handle: nil))) }

      it { expect(nodes.last).to eq('type' => 'text', 'text' => '.') }
    end

    describe 'when the author has no captured user id' do
      subject(:nodes) { described_class.attribution_nodes(quote(substack_user: create(:substack_user, name: 'Eva', handle: 'eva', user_id: nil))) }
      it { expect(nodes[3]).to eq('type' => 'text', 'text' => 'Eva',
                                   'marks' => [{ 'type' => 'link', 'attrs' => { 'href' => 'https://substack.com/@eva' } }]) }
    end
  end

  describe '.author' do
    it { expect(described_class.author(quote)).to eq('type' => 'substack_mention',
                                                        'attrs' => { 'id' => 69847396, 'label' => 'eva', 'mentionType' => 'user', 'url' => nil }) }

    it 'uses the unique handle, not the display name shared by many accounts' do
      author = described_class.author(quote(substack_user: create(:substack_user, name: 'Patrick Mill', handle: 'audiohubstudios')))
      expect(author['attrs']['label']).to eq 'audiohubstudios'
    end

    describe 'when the author has no captured user id' do
      it { expect(described_class.author(quote(substack_user: create(:substack_user, name: 'Eva', handle: 'eva', user_id: nil)))).to eq('type' => 'text', 'text' => 'Eva',
                                                                               'marks' => [{ 'type' => 'link', 'attrs' => { 'href' => 'https://substack.com/@eva' } }]) }
    end

    describe 'when the author has no handle' do
      it { expect(described_class.author(quote(substack_user: create(:substack_user, name: 'Eva', handle: nil)))['attrs']['label']).to eq 'Eva' }
    end
  end

  describe '.pronoun_wording' do
    def wording_for(pronouns) = described_class.pronoun_wording(quote(substack_user: create(:substack_user, pronouns: pronouns)))

    it { expect(wording_for('they/them')['send_love']).to eq "check 'em out and/or send them some love." }
    it { expect(wording_for('she/her')['send_love']).to eq 'check her out and/or send her some love.' }
    it { expect(wording_for('He/Him')['send_love']).to eq 'check him out and/or send him some love.' }
    it { expect(wording_for('they/them')['send_love_and_post']).to eq "send them some love and/or check out their posts. Here's one you may like:" }
    it { expect(wording_for('He/Him')['send_love_and_post']).to eq "send him some love and/or check out his posts. Here's one you may like:" }
    it { expect(wording_for('they/them')['they_are']).to eq "they're" }
    it { expect(wording_for('she/her')['they_are']).to eq "she's" }
    it { expect(wording_for('xe/xem')).to eq described_class::NEUTRAL_WORDING }
    it { expect(described_class.pronoun_wording(quote(substack_user: nil))).to eq described_class::NEUTRAL_WORDING }
  end

  describe '.more_reviews' do
    subject(:node) { described_class.more_reviews(featured) }

    let!(:featured) { quote.tap(&:save!) }
    let!(:others) { 2.times { quote.tap(&:save!) } }
    let(:verbs) { ['Enjoy', 'Peruse', 'Snuffle up', 'Savour', 'Yum up', 'Chow down', 'Gnaw', 'Gobble', 'Hoick'] }

    it { expect(node['type']).to eq 'paragraph' }
    it { expect(verbs.any? { |verb| node['content'][0]['text'] == "#{verb} all " }).to be true }
    it { expect(node['content'][1]).to eq('type' => 'text', 'text' => '3', 'marks' => [{ 'type' => 'bold' }]) }
    it { expect(node['content'][2]).to eq('type' => 'text', 'text' => ' reviews at my ') }

    describe 'when a quotation is from outside Substack' do
      before { quote(platform: 'none', substack_user: nil, author_name: 'Sarah', post_url: nil).save! }

      it { expect(node['content'][1]['text']).to eq '4' }
    end

    it { expect(node['content'][3]).to eq('type' => 'text', 'text' => 'Reviews Pages', 'marks' => [{ 'type' => 'bold' }, { 'type' => 'italic' }]) }
    it { expect(node['content'][4]).to eq('type' => 'text', 'text' => ': ') }
    it { expect(node['content'][5]).to eq('type' => 'text', 'text' => 'blargh-placeholder-text',
                                            'marks' => [{ 'type' => 'link', 'attrs' => { 'href' => described_class::REVIEWS_URL } }]) }
    it { expect(node['content'][6]).to eq('type' => 'text', 'text' => '.') }
  end

  describe '.text' do
    it { expect(described_class.text('hello')).to eq('type' => 'text', 'text' => 'hello') }
    it { expect(described_class.text(nil)).to eq('type' => 'text', 'text' => '') }
    it { expect(described_class.text('hello', marks: [{ 'type' => 'bold' }])).to eq('type' => 'text', 'text' => 'hello', 'marks' => [{ 'type' => 'bold' }]) }
  end

  describe '.link' do
    it { expect(described_class.link('https://example.com')).to eq('type' => 'link', 'attrs' => { 'href' => 'https://example.com' }) }
  end

  describe '.random_compliment' do
    it { expect(described_class.random_compliment).to eq ['cracking'] }

    it 'raises when there are fewer compliments than asked for' do
      allow(config).to receive(:subtitle_variables).and_return('compliment' => ['spiffy'])
      expect { described_class.random_compliment(n: 2) }
        .to raise_error(Substack::SubtitleTemplate::MissingVariables, /1 “compliment” value; a quotation needs 2/)
    end

    it 'draws n distinct compliments' do
      allow(SubstackSyncConfig).to receive(:instance)
        .and_return(instance_double(SubstackSyncConfig, subtitle_variables: { 'compliment' => %w[a b c] }))
      drawn = described_class.random_compliment(n: 2)
      expect(drawn.size).to eq 2
      expect(drawn.uniq.size).to eq 2
    end

    describe 'when none configured' do
      before { allow(config).to receive(:subtitle_variables).and_return({}) }
      it { expect { described_class.random_compliment }.to raise_error(Substack::SubtitleTemplate::MissingVariables) }
    end
  end

  describe '.random_quantity' do
    it { expect(described_class.random_quantity).to eq 'bags' }

    describe 'when none configured' do
      before { allow(config).to receive(:subtitle_variables).and_return({}) }
      it { expect { described_class.random_quantity }.to raise_error(Substack::SubtitleTemplate::MissingVariables) }
    end
  end

  describe '.wording_problems' do
    it { expect(described_class.wording_problems('compliment' => %w[a b], 'quantity' => ['bags'])).to eq [] }

    it 'names each thing the wording lacks' do
      expect(described_class.wording_problems('compliment' => ['a']))
        .to eq ['need at least 2 “compliment” values for the quotations’ wording',
                'need at least 1 “quantity” value for the quotations’ wording']
    end
  end
end
