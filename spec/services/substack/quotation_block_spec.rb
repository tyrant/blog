# frozen_string_literal: true

require 'rails_helper'

RSpec.describe Substack::QuotationBlock do
  # Quotation units draw their thank-you wording from the subtitle variables.
  before { SubstackSyncConfig.instance.update!(subtitle_variables_json: { compliment: %w[spiffy cracking], quantity: %w[bags] }.to_json) }

  def quote(attrs = {})
    SubstackQuotation.new({ quotation: 'a blurb', post_title: 'Ch 1',
                            post_url: 'https://pub.substack.com/p/ch-1',
                            comment_url: 'https://pub.substack.com/p/ch-1/comment/42',
                            substack_user: create(:substack_user, name: 'Eva', handle: 'eva') }.merge(attrs))
  end

  describe '.build' do
    subject(:blocks) { described_class.build(quote) }

    it { expect(blocks.size).to eq 3 }

    it 'heads with the post title linked to the post' do
      expect(blocks[0]['type']).to eq 'heading'
      expect(blocks[0]['content'][0]['text']).to eq 'Ch 1'
      expect(blocks[0]['content'][0].dig('marks', 0, 'attrs', 'href')).to eq 'https://pub.substack.com/p/ch-1'
    end

    it 'italicises the quote inside a blockquote' do
      node = blocks[1]['content'][0]['content'][0]
      expect(blocks[1]['type']).to eq 'blockquote'
      expect(node['text']).to eq '“a blurb”'
      expect(node['marks'].map { |m| m['type'] }).to include 'em'
    end

    it 'includes a 🔗 linking the original comment inside the quote line' do
      link = blocks[1]['content'][0]['content'].find { |n| n['text'] == '🔗' }
      expect(link.dig('marks', 0, 'attrs', 'href')).to eq 'https://pub.substack.com/p/ch-1/comment/42'
    end

    it 'omits the comment link when there is no comment_url' do
      nodes = described_class.build(quote(comment_url: nil))[1]['content'][0]['content']
      expect(nodes.none? { |n| n['text'] == '🔗' }).to be true
    end

    it 'trails the quote line with an em-dash and the linked author' do
      nodes = blocks[1]['content'][0]['content']
      expect(nodes[-2]['text']).to eq ' — '
      expect(nodes.last['text']).to eq 'Eva'
      expect(nodes.last.dig('marks', 0, 'attrs', 'href')).to eq 'https://substack.com/@eva'
    end

    it 'renders the author as plain text when there is no profile handle' do
      nodes = described_class.build(quote(substack_user: create(:substack_user, name: 'Eva', handle: nil)))[1]['content'][0]['content']
      expect(nodes.last).to eq('type' => 'text', 'text' => 'Eva')
    end

    it 'closes the unit with a centred "." spacer' do
      expect(blocks[2]['attrs']['textAlign']).to eq 'center'
      expect(blocks[2]['content'][0]['text']).to eq '.'
    end
  end

  describe '.unit' do
    let(:embed) { { 'size' => 'sm', 'id' => 7 } }
    let(:unit) { described_class.unit(quote(quotation: 'card quote', post_embed: embed)) }

    before do
      SubstackSyncConfig.instance.update!(publication_host: 'pub.substack.com', reviews_page_size: 20, reviews_draft_id: 555,
                                          subtitle_variables_json: '{"compliment": ["gnarly", "cracking"], "quantity": ["bags"]}')
    end

    it 'is card, quote, signature line, then a centred h5 "." spacer' do
      expect(unit.map { |b| b['type'] }).to eq %w[digestPostEmbed blockquote paragraph heading]
      expect(unit[3]).to eq described_class.trailing_spacer
    end

    it 'leads with the post-title heading when there is no embed snapshot' do
      expect(described_class.unit(quote).first).to eq described_class.heading(quote)
    end

    it 'drops the spacer with spacer: false' do
      expect(described_class.unit(quote(post_embed: embed), spacer: false).map { |b| b['type'] })
        .to eq %w[digestPostEmbed blockquote paragraph]
    end

    it 'block-quotes only the italic quote' do
      expect(unit[1]).to eq described_class.quote_only_blockquote(quote(quotation: 'card quote'))
    end

    describe 'the signature line' do
      let(:signature) { unit[2]['content'] }

      it 'reads "🔗 — <Blizzard-style thanks to the author>"' do
        expect(signature.map { |n| n['text'] || "@#{n.dig('attrs', 'name').downcase}" }.join)
          .to match(/\A🔗 — Bags of thanks to the Most \w+ @eva, they're \w+, do check 'em out/)
      end

      it 'names the author with a real Substack mention when they have a Substack user id' do
        eva = create(:substack_user, name: 'Eva', handle: 'eva', user_id: 69847396)
        nodes = described_class.unit(quote(substack_user: eva, post_embed: embed))[2]['content']
        expect(nodes).to include(a_hash_including('type' => 'substack_mentions', 'attrs' => a_hash_including('id' => 69847396, 'name' => 'Eva')))
      end

      it 'falls back to plain @handle text for an author with no Substack user id' do
        nodes = described_class.unit(quote(substack_user: create(:substack_user, name: 'Eva', handle: 'eva', user_id: nil)))[2]['content']
        expect(nodes).to include('type' => 'text', 'text' => '@eva')
      end

      it "links the 🔗 to the review's spot on its Reviews page" do
        saved = quote.tap(&:save!)
        link = described_class.unit(saved)[2]['content'][0]
        expect(link['text']).to eq '🔗'
        expect(link.dig('marks', 0, 'attrs', 'href')).to eq 'https://pub.substack.com/p/reviews?open=false#%C2%A71'
      end

      it 'links the 🔗 to the comment for a quotation not on the Reviews pages' do
        expect(signature[0].dig('marks', 0, 'attrs', 'href')).to eq 'https://pub.substack.com/p/ch-1/comment/42'
      end
    end
  end

  describe '.review_unit' do
    before do
      allow(SubstackSyncConfig).to receive(:instance).and_return(
        instance_double(SubstackSyncConfig, subtitle_variables: { 'quantity' => ['bags'] })
      )
      allow(Substack::Blizzard::QuotationNote).to receive(:random_compliment).with(n: 2).and_return(%w[gnarly cracking])
    end

    let(:eva) { create(:substack_user, name: 'Eva', handle: 'eva', pronouns: 'she/her', user_id: 69847396, photo_url: 'https://cdn/eva.png') }
    let(:unit) { described_class.review_unit(quote(post_embed: { 'size' => 'sm' }, substack_user: eva), number: 12) }
    let(:signature) { unit[3]['content'] }

    # The signature as it reads, a mention showing as @<name>.
    def read(nodes)
      nodes.map { |n| n['type'] == 'substack_mentions' ? "@#{n.dig('attrs', 'name')}" : n['text'] }.join
    end

    it { expect(unit.map { |b| b['type'] }).to eq %w[heading digestPostEmbed blockquote paragraph heading] }
    it { expect(unit[0]).to eq described_class.review_number(12) }
    it { expect(unit[4]).to eq described_class.review_spacer }

    it 'block-quotes only the italic quote' do
      expect(unit[2]['content'].size).to eq 1
      expect(unit[2]['content'][0]['content']).to eq [{ 'type' => 'text', 'text' => '“a blurb”', 'marks' => [{ 'type' => 'em' }] }]
    end

    it 'signs it "🔗 — <Blizzard-style thanks>" in post marks, mentioning the author' do
      expect(read(signature))
        .to eq "🔗 — Bags of thanks to the Most Gnarly @Eva, she's cracking, do check her out and/or send her some love."
      expect(signature[0].dig('marks', 0, 'attrs', 'href')).to eq 'https://pub.substack.com/p/ch-1/comment/42'
      expect(signature.find { |n| n['text'] == 'Most ' }['marks']).to eq [{ 'type' => 'em' }]
      expect(signature.find { |n| n['text'] == 'cracking' }['marks']).to eq [{ 'type' => 'strong' }, { 'type' => 'em' }]
    end

    it 'names the author with a real Substack mention, not @handle text to fix by hand' do
      expect(signature.find { |n| n['type'] == 'substack_mentions' }).to eq described_class.mention(quote(substack_user: eva)).deep_merge(
        'attrs' => { 'uuid' => signature.find { |n| n['type'] == 'substack_mentions' }.dig('attrs', 'uuid') }
      )
      expect(signature.none? { |n| n['text'].to_s.include?('@') }).to be true
    end

    it 'falls back to plain @handle text for an author with no Substack user id' do
      nodes = described_class.review_unit(quote(substack_user: create(:substack_user, name: 'Eva', handle: 'eva', user_id: nil)), number: 1)[3]['content']
      expect(nodes).to include('type' => 'text', 'text' => '@eva')
      expect(nodes.none? { |n| n['type'] == 'substack_mentions' }).to be true
    end

    it 'follows the number with the post-title heading when there is no embed snapshot' do
      expect(described_class.review_unit(quote, number: 1)[1]).to eq described_class.heading(quote)
    end

    it 'omits the 🔗 when there is no comment_url' do
      nodes = described_class.review_unit(quote(comment_url: nil), number: 1)[3]['content']
      expect(nodes.first['text']).to eq ' — '
    end

    describe 'for a blurb from outside Substack' do
      let(:blurb) do
        quote(platform: 'none', substack_user: nil, author_name: 'Sarah Jane Barnett', post_title: 'Part 1: The Knights of Raw Phwoar',
              post_url: 'https://mikeyclarke.co.nz/phwoar', comment_url: 'https://mikeyclarke.co.nz/phwoar')
      end
      let(:unit) { described_class.review_unit(blurb, number: 4) }

      it { expect(unit.map { |b| b['type'] }).to eq %w[heading heading blockquote paragraph heading] }
      it { expect(unit[1]).to eq described_class.heading(blurb) }

      it 'thanks them by name, without sending readers to check them out' do
        expect(unit[3]['content'].map { |n| n['text'] }.join)
          .to eq "🔗 — Bags of thanks to the Most Gnarly Sarah Jane Barnett, they're cracking."
      end

      it 'has no heading when it is about nothing in particular' do
        expect(described_class.review_unit(quote(post_title: nil, post_url: nil), number: 4).map { |b| b['type'] })
          .to eq %w[heading blockquote paragraph heading]
      end
    end
  end

  describe '.mention' do
    let(:user) { create(:substack_user, name: 'Pep WritesShortShorts', handle: 'pep', user_id: 497368054, photo_url: 'https://cdn/pep.jpeg') }

    it 'is the node Substack\'s post editor makes from its @ menu, named as Substack shows them' do
      expect(described_class.mention(quote(substack_user: user))).to match(
        'type' => 'substack_mentions',
        'attrs' => { 'name' => 'Pep WritesShortShorts', 'id' => 497368054, 'type' => 'user', 'url' => nil,
                     'photo_url' => 'https://cdn/pep.jpeg', 'uuid' => a_string_matching(/\A\h{8}-\h{4}-\h{4}-\h{4}-\h{12}\z/) }
      )
    end

    it 'gives each mention its own uuid' do
      expect(described_class.mention(quote(substack_user: user)).dig('attrs', 'uuid'))
        .not_to eq described_class.mention(quote(substack_user: user)).dig('attrs', 'uuid')
    end

    it 'leaves the photo out when the lookup found none' do
      user.update!(photo_url: '')
      expect(described_class.mention(quote(substack_user: user)).dig('attrs', 'photo_url')).to be_nil
    end

    it 'falls back to the handle without a display name' do
      user.update!(name: nil)
      expect(described_class.mention(quote(substack_user: user)).dig('attrs', 'name')).to eq 'pep'
    end

    it { expect(described_class.mention(quote(substack_user: create(:substack_user, handle: 'nid', user_id: nil)))).to be_nil }
    it { expect(described_class.mention(quote(substack_user: nil))).to be_nil }
  end

  describe '.review_author' do
    it 'is a Substack mention for an author with a Substack user id' do
      node = described_class.review_author(quote(substack_user: create(:substack_user, name: 'Eva', handle: 'eva', user_id: 69847396)))
      expect(node).to match a_hash_including('type' => 'substack_mentions', 'attrs' => a_hash_including('id' => 69847396))
    end

    it 'falls back to plain @handle text with no Substack user id' do
      node = described_class.review_author(quote(substack_user: create(:substack_user, name: 'Eva', handle: 'eva', user_id: nil)))
      expect(node).to eq('type' => 'text', 'text' => '@eva')
    end

    it 'falls back to the plain name with neither user id nor handle' do
      node = described_class.review_author(quote(substack_user: create(:substack_user, name: 'Eva', handle: nil, user_id: nil)))
      expect(node).to eq('type' => 'text', 'text' => 'Eva')
    end

    it 'names an author from outside Substack as typed in, linked to their page' do
      node = described_class.review_author(quote(platform: 'medium', substack_user: nil, author_name: 'Sarah', author_url: 'https://medium.com/@sarah'))
      expect(node).to eq('type' => 'text', 'text' => 'Sarah', 'marks' => [described_class.link('https://medium.com/@sarah')])
    end

    it 'calls an author with no name a reader' do
      expect(described_class.review_author(quote(platform: 'none', substack_user: nil))).to eq('type' => 'text', 'text' => 'reader')
    end
  end

  describe '.review_number' do
    it { expect(described_class.review_number(7)).to eq('type' => 'heading', 'attrs' => { 'textAlign' => nil, 'level' => 4 },
                                                         'content' => [{ 'type' => 'text', 'text' => '#7' }]) }
  end

  describe '.review_spacer' do
    it { expect(described_class.review_spacer).to eq('type' => 'heading', 'attrs' => { 'textAlign' => 'left', 'level' => 6 }) }
  end

  describe '.card' do
    it { expect(described_class.card(quote)).to be_nil }

    it 'gives each card a unique nodeId' do
      quotation = quote(post_embed: { 'size' => 'sm' })
      expect(described_class.card(quotation)['attrs']['nodeId']).to_not eq described_class.card(quotation)['attrs']['nodeId']
    end

    it 'forces the "sm" size regardless of the stored snapshot size' do
      lead = described_class.card(quote(post_embed: { 'size' => 'md', 'id' => 7 }))
      expect(lead['attrs']).to include('size' => 'sm', 'id' => 7)
    end

    it 'captions the card with the quote text' do
      lead = described_class.card(quote(quotation: 'card quote', post_embed: { 'size' => 'sm' }))
      expect(lead['attrs']['caption']).to eq '“card quote”'
    end
  end

  describe '.quote_blockquote' do
    subject(:attribution_nodes) { described_class.quote_blockquote(quote)['content'][1]['content'] }

    it 'links a 🔗 to the comment, then an em-dash and the linked author, unmarked' do
      expect(attribution_nodes.map { |n| n['text'] }).to eq ['🔗', ' — ', 'Eva']
      expect(attribution_nodes[0].dig('marks', 0, 'attrs', 'href')).to eq 'https://pub.substack.com/p/ch-1/comment/42'
      expect(attribution_nodes[2].dig('marks', 0, 'attrs', 'href')).to eq 'https://substack.com/@eva'
      expect(attribution_nodes.flat_map { |n| Array(n['marks']).map { |m| m['type'] } }).to_not include 'em'
    end

    it 'omits the comment link when there is no comment_url' do
      nodes = described_class.quote_blockquote(quote(comment_url: nil))['content'][1]['content']
      expect(nodes.map { |n| n['text'] }).to eq [' — ', 'Eva']
    end

    it 'renders the author as plain text when there is no profile handle' do
      nodes = described_class.quote_blockquote(quote(substack_user: create(:substack_user, name: 'Eva', handle: nil)))['content'][1]['content']
      expect(nodes.last).to eq('type' => 'text', 'text' => 'Eva')
    end
  end

  describe '.callout' do
    subject(:callout) { described_class.callout(quote) }

    before { SubstackSyncConfig.instance.update!(publication_host: 'pub.substack.com', reviews_page_size: 20, reviews_draft_id: 555) }

    let(:nodes) { callout['content'][0]['content'] }

    it 'is a Callout Block holding one paragraph' do
      expect(callout['type']).to eq 'calloutBlock'
      expect(callout['content'].map { |b| b['type'] }).to eq %w[paragraph]
    end

    it 'carries the italic quote, 🔗 and author on that one line' do
      expect(nodes.map { |n| n['text'] || n.dig('attrs', 'name') }).to eq ['“a blurb”', ' ', '🔗', ' — ', 'Eva']
      expect(nodes[0]['marks'].map { |m| m['type'] }).to include 'em'
    end

    it 'names the author with a real Substack mention when they have a Substack user id' do
      eva = create(:substack_user, name: 'Eva', handle: 'eva', user_id: 69847396)
      author_node = described_class.callout(quote(substack_user: eva))['content'][0]['content'].last
      expect(author_node).to match a_hash_including('type' => 'substack_mentions', 'attrs' => a_hash_including('id' => 69847396, 'name' => 'Eva'))
    end

    it 'falls back to plain @handle text for an author with no Substack user id' do
      author_node = described_class.callout(quote(substack_user: create(:substack_user, name: 'Eva', handle: 'eva', user_id: nil)))['content'][0]['content'].last
      expect(author_node).to eq('type' => 'text', 'text' => '@eva')
    end

    it "links the 🔗 to the review's spot on its Reviews page" do
      saved = quote.tap(&:save!)
      link = described_class.callout(saved)['content'][0]['content'][2]
      expect(link.dig('marks', 0, 'attrs', 'href')).to eq 'https://pub.substack.com/p/reviews?open=false#%C2%A71'
    end

    it 'links the 🔗 to the comment for a quotation not on the Reviews pages' do
      expect(nodes[2].dig('marks', 0, 'attrs', 'href')).to eq 'https://pub.substack.com/p/ch-1/comment/42'
    end
  end

  describe '.triplet_at?' do
    let(:content) { [{ 'type' => 'paragraph' }] + described_class.build(quote) }

    it { expect(described_class.triplet_at?(content, 1)).to be true }
    it { expect(described_class.triplet_at?(content, 0)).to be false }

    it 'matches a card-led unit whose third block is a bare paragraph' do
      card = described_class.card(quote(post_embed: { 'size' => 'sm' }))
      unit = [card, described_class.build(quote)[1], { 'type' => 'paragraph', 'content' => [{ 'type' => 'text', 'text' => '.' }] }]
      expect(described_class.triplet_at?(unit, 0)).to be true
    end

    it 'matches the current footer unit, with or without its spacer' do
      [true, false].each do |spacer|
        expect(described_class.triplet_at?(described_class.unit(quote(post_embed: { 'size' => 'sm' }), spacer: spacer), 0)).to be true
      end
    end

    it 'matches a footer unit naming its author with a mention' do
      eva = create(:substack_user, name: 'Eva', handle: 'eva', user_id: 69847396)
      expect(described_class.triplet_at?(described_class.unit(quote(substack_user: eva)), 0)).to be true
    end

    it 'matches an earlier card/attributed-blockquote/spacer unit' do
      unit = [described_class.card(quote(post_embed: { 'size' => 'sm' })), described_class.quote_blockquote(quote), described_class.trailing_spacer]
      expect(described_class.triplet_at?(unit, 0)).to be true
    end

  end

  describe '.walk_units' do
    it 'counts a run of card-shape units and returns the index past it' do
      content = [{ 'type' => 'paragraph' }] +
        described_class.unit(quote(post_embed: { 'size' => 'sm' })) +
        described_class.unit(quote(post_embed: { 'size' => 'sm' })) +
        [{ 'type' => 'horizontal_rule' }]
      expect(described_class.walk_units(content, 1)).to eq [2, 9]
    end

    it 'counts spacer-less card units (the current layout) up to the next block' do
      content = described_class.unit(quote(post_embed: { 'size' => 'sm' }), spacer: false) +
        described_class.unit(quote(post_embed: { 'size' => 'sm' }), spacer: false) +
        [{ 'type' => 'button' }]
      expect(described_class.walk_units(content, 0)).to eq [2, 6]
    end

    it 'counts a run of earlier card/attributed-blockquote units' do
      earlier = [described_class.card(quote(post_embed: { 'size' => 'sm' })), described_class.quote_blockquote(quote)]
      content = earlier + earlier + [{ 'type' => 'button' }]
      expect(described_class.walk_units(content, 0)).to eq [2, 4]
    end

    it 'does not swallow a following paragraph as a spacer-less unit’s spacer' do
      content = described_class.unit(quote(post_embed: { 'size' => 'sm' }), spacer: false) +
        [{ 'type' => 'paragraph', 'content' => [{ 'type' => 'text', 'text' => 'Enjoy oodles more kudos' }] }]
      expect(described_class.walk_units(content, 0)).to eq [1, 3]
    end

    it 'counts a mixed run of legacy and card-shape units' do
      content = described_class.build(quote) + described_class.unit(quote(post_embed: { 'size' => 'sm' }))
      expect(described_class.walk_units(content, 0)).to eq [2, 7]
    end
  end

  describe '.rotate' do
    let(:content) do
      [{ 'type' => 'paragraph', 'content' => [] }] +
        described_class.build(quote(quotation: 'first')) +
        described_class.build(quote(quotation: 'second')) +
        [{ 'type' => 'horizontal_rule' }]
    end
    let(:fresh) { [quote(quotation: 'fresh A'), quote(quotation: 'fresh B'), quote(quotation: 'fresh C')] }

    it 'swaps the run of triplets for the same count of fresh ones' do
      result = described_class.rotate(content, fresh)
      quotes = result.select { |b| b['type'] == 'blockquote' }.map { |b| b['content'][0]['content'][0]['text'] }
      expect(quotes).to eq ['“fresh A”', '“fresh B”']
    end

    it 'preserves the surrounding blocks' do
      result = described_class.rotate(content, fresh)
      expect([result.first['type'], result.last['type']]).to eq %w[paragraph horizontal_rule]
    end

    it 'leaves content with no quotation run untouched' do
      plain = [{ 'type' => 'paragraph' }]
      expect(described_class.rotate(plain, fresh)).to eq plain
    end

    it 'swaps a run of card-shape units for fresh ones, preserving the shape' do
      card_content = [{ 'type' => 'paragraph' }] +
        described_class.unit(quote(quotation: 'old', post_embed: { 'size' => 'sm' }))
      fresh_with_embed = [quote(quotation: 'new', post_embed: { 'size' => 'sm' })]
      result = described_class.rotate(card_content, fresh_with_embed)
      expect(result[1]['attrs']['caption']).to eq '“new”'
      expect(result.size).to eq 5
    end

    it 'upgrades an earlier spacer-less card run to the current shape, still spacer-less' do
      earlier = [{ 'type' => 'paragraph' }, described_class.card(quote(post_embed: { 'size' => 'sm' })),
                 described_class.quote_blockquote(quote), { 'type' => 'button' }]
      result = described_class.rotate(earlier, [quote(quotation: 'new', post_embed: { 'size' => 'sm' })])
      expect(result.map { |b| b['type'] }).to eq %w[paragraph digestPostEmbed blockquote paragraph button]
    end

    it 'keeps a spacer-less run spacer-less' do
      card_content = [{ 'type' => 'paragraph' }] +
        described_class.unit(quote(quotation: 'old', post_embed: { 'size' => 'sm' }), spacer: false) +
        [{ 'type' => 'button' }]
      fresh_with_embed = [quote(quotation: 'new', post_embed: { 'size' => 'sm' })]
      result = described_class.rotate(card_content, fresh_with_embed)
      expect(result.map { |b| b['type'] }).to eq %w[paragraph digestPostEmbed blockquote paragraph button]
      expect(result[1]['attrs']['caption']).to eq '“new”'
    end
  end
end
