# frozen_string_literal: true

require 'rails_helper'

RSpec.describe Substack::ReviewsPageSyncer do
  let(:config) { SubstackSyncConfig.instance }
  let(:client) { instance_double(Substack::Client) }

  # The Blizzard thank-you wording draws two distinct compliments; configured as in prod.
  before { SubstackSyncConfig.instance.update!(subtitle_variables_json: { compliment: %w[spiffy cracking], quantity: %w[bags] }.to_json) }

  def quote(attrs = {})
    SubstackQuotation.create!({ quotation: 'a blurb', comment_url: 'https://sub/p/a/comment/1',
                                post_url: 'https://sub/p/a', post_title: 'A', substack_user: create(:substack_user, name: 'Eva', handle: 'eva') }.merge(attrs))
  end

  def body_doc
    doc = nil
    expect(client).to have_received(:update_draft) { |_id, attrs| doc = JSON.parse(attrs[:draft_body]) }
    doc
  end

  subject(:sync) { described_class.execute(client: client, config: config) }

  # The syncer triggers a nav sync at the end; stub it out by default so it never
  # touches the client double (its own behaviour is covered in nav_syncer_spec).
  before { allow(Substack::NavSyncer).to receive(:execute).and_return([]) }

  context 'with a configured draft id' do
    let!(:first) { quote(quotation: 'first') }

    before do
      config.update!(reviews_draft_id: 555)
      allow(client).to receive(:get_draft).with(555)
        .and_return('draft_title' => 'Reviews', 'draft_subtitle' => '', 'is_published' => false)
      allow(client).to receive(:update_draft)
      allow(Substack::QuotationEmbed).to receive(:execute).and_return(nil)
    end

    it 'writes to the configured draft' do
      sync
      expect(client).to have_received(:update_draft).with(555, hash_including(draft_body: kind_of(String)))
    end

    it 'titles page 1 and preserves the subtitle' do
      sync
      expect(client).to have_received(:update_draft).with(555, hash_including(draft_title: 'Sexyverse Advice Reviews Page 1'))
    end

    it 'lists every featurable quotation as a blockquote' do
      quote(quotation: 'second')
      sync
      expect(body_doc['content'].count { |b| b['type'] == 'blockquote' }).to eq 2
    end

    it 'renders quotations in stored position order' do
      first.update!(position: 2)
      quote(quotation: 'second').update!(position: 1)
      sync
      quotes = body_doc['content'].select { |b| b['type'] == 'blockquote' }
        .map { |b| b['content'][0]['content'][0]['text'] }
      expect(quotes).to eq ['“second”', '“first”']
    end

    it 'lists quotations missing a post url too' do
      quote(quotation: 'incomplete', post_url: nil, post_title: nil, substack_user: nil)
      sync
      expect(body_doc['content'].count { |b| b['type'] == 'blockquote' }).to eq 2
    end

    it 'lists a quotation from outside Substack, without asking Substack for a card for its link' do
      quote(quotation: 'a blurb', platform: 'none', substack_user: nil, author_name: 'Sarah', comment_url: 'https://mikeyclarke.co.nz/x',
            post_url: 'https://mikeyclarke.co.nz/x', post_title: 'Part 1')
      sync
      expect(body_doc['content'].count { |b| b['type'] == 'blockquote' }).to eq 2
      expect(Substack::QuotationEmbed).to_not have_received(:execute).with(hash_including(post_url: 'https://mikeyclarke.co.nz/x'))
    end

    def signature_for(quote_text)
      content = body_doc['content']
      quote_index = content.index { |b| b['type'] == 'blockquote' && b['content'][0]['content'][0]['text'] == "“#{quote_text}”" }
      content[quote_index + 1]['content']
    end

    it 'mentions each author on Substack, rather than leaving @handle text to fix by hand' do
      sync
      expect(signature_for(first.quotation)).to include(
        a_hash_including('type' => 'substack_mentions', 'attrs' => a_hash_including('id' => first.substack_user.user_id, 'name' => 'Eva'))
      )
    end

    it 'mentions an author missing a profile handle, by their Substack id' do
      quote(quotation: 'no-handle', substack_user: create(:substack_user, name: 'Eva', handle: nil, user_id: 4242))
      sync
      expect(signature_for('no-handle')).to include(a_hash_including('type' => 'substack_mentions', 'attrs' => a_hash_including('id' => 4242)))
    end

    it 'includes quotations whose author has neither handle nor Substack id, as a plain-text author name' do
      quote(quotation: 'no-author', substack_user: create(:substack_user, name: 'Eva', handle: nil, user_id: nil))
      sync
      expect(signature_for('no-author')).to include('type' => 'text', 'text' => 'Eva')
    end

    it 'falls back to a plain post-title heading when no embed can be built' do
      sync
      expect(body_doc['content'][1]).to eq Substack::QuotationBlock.heading(first)
    end

    it 'builds no card when no embed can be built' do
      sync
      expect(body_doc['content'].none? { |b| b['type'] == 'digestPostEmbed' }).to be true
    end

    it 'heads each review with its number' do
      sync
      expect(body_doc['content'][0]).to eq('type' => 'heading', 'attrs' => { 'textAlign' => nil, 'level' => 4 },
                                           'content' => [{ 'type' => 'text', 'text' => '#1' }])
    end

    context 'with a stored embed snapshot' do
      let(:snapshot) { { 'size' => 'sm', 'id' => 192565792, 'title' => 'A', 'isEditorNode' => true } }
      let!(:first) { quote(quotation: 'first', post_embed: snapshot) }

      it 'leads each review with the snapshot as a post-embed card, captioned with the quote' do
        sync
        card = body_doc['content'].find { |b| b['type'] == 'digestPostEmbed' }
        expect(card['attrs']).to include('id' => 192565792, 'title' => 'A', 'size' => 'sm', 'caption' => '“first”')
      end

      it 'numbers the review, then the card, quote and signature, not a linked post-title heading' do
        sync
        expect(body_doc['content'].first(4).map { |b| b['type'] }).to eq %w[heading digestPostEmbed blockquote paragraph]
      end

      it 'closes the review with an empty, left-aligned h6 spacer' do
        sync
        expect(body_doc['content'][4]).to eq('type' => 'heading', 'attrs' => { 'textAlign' => 'left', 'level' => 6 })
      end

      it 'block-quotes only the quote, with the 🔗 — thank-you signature beneath it' do
        sync
        quote, signature = body_doc['content'][2], body_doc['content'][3]
        expect(quote['content'].map { |p| p['content'].map { |n| n['text'] }.join }).to eq ['“first”']
        expect(signature['content'].first(2).map { |n| n['text'] }).to eq ['🔗', ' — ']
        expect(signature['content'].map { |n| n['text'] }.join).to include 'of thanks to the'
      end

      it 'gives each card a unique nodeId' do
        quote(quotation: 'second', post_embed: snapshot)
        sync
        ids = body_doc['content'].select { |b| b['type'] == 'digestPostEmbed' }.map { |b| b['attrs']['nodeId'] }
        expect(ids.uniq.size).to eq 2
      end
    end

    context 'when a quotation has no snapshot yet' do
      let(:snapshot) { { 'size' => 'sm', 'id' => 99, 'isEditorNode' => true } }

      before { allow(Substack::QuotationEmbed).to receive(:execute).and_return(snapshot) }

      it 'lazily builds and stores the snapshot' do
        sync
        expect(first.reload.post_embed).to eq snapshot
      end

      it 'fetches once per post url across duplicate quotations' do
        quote(quotation: 'second')
        sync
        expect(Substack::QuotationEmbed).to have_received(:execute).once
      end
    end

    context 'with a manually-authored intro above the review list' do
      let(:intro) { { 'type' => 'paragraph', 'content' => [{ 'type' => 'text', 'text' => 'Good gracious gumdrops.' }] } }
      let(:existing) { { 'type' => 'doc', 'content' => [intro] + Substack::QuotationBlock.build(first) } }

      before do
        allow(client).to receive(:get_draft).with(555)
          .and_return('draft_title' => 'Reviews', 'draft_subtitle' => '', 'is_published' => false,
                      'draft_body' => JSON.generate(existing))
      end

      it 'keeps the intro block above the regenerated triplets' do
        sync
        expect(body_doc['content'].first).to eq intro
      end

      it 'regenerates the review list once, not stacking the old run' do
        sync
        expect(body_doc['content'].count { |b| b['type'] == 'blockquote' }).to eq 1
      end

      context 'when the existing review region is the current card + attribution shape' do
        let(:card_quotation) do
          SubstackQuotation.new(quotation: 'x', post_title: 'P', post_url: 'https://pub/p/x',
                                comment_url: 'https://pub/p/x/comment/1', substack_user: create(:substack_user, name: 'A', handle: 'a'), post_embed: { 'canonical_url' => 'https://pub/p/x' })
        end
        let(:existing) { { 'type' => 'doc', 'content' => [intro] + Substack::QuotationBlock.unit(card_quotation) } }

        it 'still finds the boundary and keeps the intro above the regenerated list' do
          sync
          expect(body_doc['content'].first).to eq intro
        end

        it 'strips the stale card + attribution pair rather than folding it into the intro' do
          sync
          expect(body_doc['content'].none? { |b| b['type'] == 'digestPostEmbed' }).to be true
        end
      end

      context 'when the existing review region is already numbered' do
        let(:existing) { { 'type' => 'doc', 'content' => [intro] + Substack::QuotationBlock.review_unit(first, number: 1) } }

        it 'folds the "#1" heading into the review region, not the intro' do
          sync
          expect(body_doc['content'].count { |b| b == Substack::QuotationBlock.review_number(1) }).to eq 1
        end

        it 'keeps the intro above the regenerated list' do
          sync
          expect(body_doc['content'].first).to eq intro
        end
      end

      context 'when the first review carries a cover thumbnail' do
        let(:thumb) { { 'type' => 'captionedImage', 'content' => [{ 'type' => 'image2', 'attrs' => { 'src' => 'x' } }] } }
        let(:existing) { { 'type' => 'doc', 'content' => [intro, thumb] + Substack::QuotationBlock.build(first) } }

        it 'folds the leading thumbnail into the review region, not the intro' do
          sync
          expect(body_doc['content'].first).to eq intro
        end
      end
    end

    describe 'subscribe CTA' do
      let(:cta_heading) do
        { 'type' => 'heading', 'attrs' => { 'level' => 3 },
          'content' => [{ 'type' => 'text', 'text' => 'Bullshit Emeritus: SUBSCRIBE' }] }
      end
      let(:cta_paragraph) do
        { 'type' => 'paragraph', 'content' => [{ 'type' => 'text', 'text' => 'Crave advanced Bullshit? Subscribe!' }] }
      end
      # TemplateCapturer's wrap stops right before the subscribeWidget block, so
      # the button and whatever follows it are siblings after the syncIf, not
      # nested inside it.
      let(:subscribe_widget) { { 'type' => 'subscribeWidget' } }
      let(:closing_paragraph) do
        { 'type' => 'paragraph', 'content' => [{ 'type' => 'text', 'text' => 'And then! Like! Comment! Restack!' }] }
      end
      let(:cta_blocks) { [cta_heading, cta_paragraph, subscribe_widget, closing_paragraph] }

      it 'appends nothing when the footer template has no matching heading' do
        config.update!(footer_json: [{ 'type' => 'paragraph', 'content' => [{ 'type' => 'text', 'text' => 'unrelated' }] }])
        sync
        texts = body_doc['content'].flat_map { |b| Array(b['content']).map { |n| n['text'] } }
        expect(texts).to_not include('unrelated')
      end

      context 'when the footer template has a tag-gated subscribe pitch' do
        before do
          config.update!(footer_json: [
            { 'type' => 'syncIf', 'attrs' => { 'tag' => 'Shite Advice' }, 'content' => [cta_heading, cta_paragraph] },
            subscribe_widget,
            closing_paragraph
          ])
        end

        it 'appends the pitch, subscribe button, and closing paragraph below the bottom pagination nav' do
          sync
          expect(body_doc['content'].last(4)).to eq cta_blocks
        end

        it 'unwraps the syncIf so it is not tag-gated on Reviews pages' do
          sync
          expect(body_doc['content']).to_not include(hash_including('type' => 'syncIf'))
        end

        it 'does not duplicate the CTA when the page already carries it from a previous sync' do
          previous = { 'type' => 'doc', 'content' => Substack::QuotationBlock.build(first) + cta_blocks }
          allow(client).to receive(:get_draft).with(555)
            .and_return('draft_title' => 'Reviews', 'draft_subtitle' => '', 'is_published' => false,
                        'draft_body' => JSON.generate(previous))
          sync
          expect(body_doc['content'].count { |b| b == cta_heading }).to eq 1
        end
      end

      context 'when the footer template has the current layout: audience blocks, links section last' do
        def dynamic(audiences, text)
          { 'type' => 'dynamicContent', 'attrs' => { 'audiences' => audiences },
            'content' => [{ 'type' => 'paragraph', 'content' => [{ 'type' => 'text', 'text' => text }] }] }
        end

        let(:emeritus) do
          [dynamic(%w[paid_sub founding_sub], 'Bullshit Emeritus: hawt stuff'),
           dynamic(%w[non_sub], 'Bullshit Emeritus: crave more? Subscribe!'),
           dynamic(%w[free_sub], 'Bullshit Emeritus: you’re hip')]
        end
        let(:current_cta) { emeritus + [subscribe_widget, dynamic(%w[free_sub non_sub], 'Holy balls, a treat'), closing_paragraph] }
        let(:moonwalks) do
          { 'type' => 'heading', 'attrs' => { 'textAlign' => 'center', 'level' => 5 },
            'content' => [{ 'type' => 'text', 'text' => 'This post also moonwalks resplendent twixt' }] }
        end

        before do
          config.update!(footer_json: [{ 'type' => 'horizontal_rule' }, { 'type' => 'paragraph', 'content' => [{ 'type' => 'text', 'text' => 'THANK YOU' }] },
                                       { 'type' => 'horizontal_rule' }] +
                                      current_cta +
                                      [{ 'type' => 'horizontal_rule' }, moonwalks,
                                       { 'type' => 'syncPlatformLinks', 'attrs' => { 'textAlign' => 'center', 'level' => 4 } }])
        end

        it 'appends the audience blocks through the closing paragraph, stopping before the links section' do
          sync
          expect(body_doc['content'].last(current_cta.size)).to eq current_cta
          expect(body_doc['content']).to_not include(moonwalks)
          expect(body_doc['content']).to_not include(hash_including('type' => 'syncPlatformLinks'))
        end

        it 'does not duplicate the CTA when the page already carries it from a previous sync' do
          previous = { 'type' => 'doc', 'content' => Substack::QuotationBlock.build(first) + current_cta }
          allow(client).to receive(:get_draft).with(555)
            .and_return('draft_title' => 'Reviews', 'draft_subtitle' => '', 'is_published' => false,
                        'draft_body' => JSON.generate(previous))
          sync
          expect(body_doc['content'].count { |b| b == emeritus.first }).to eq 1
        end
      end
    end

    describe 'a draft_subtitle rejection' do
      before do
        attempts = 0
        allow(client).to receive(:update_draft) do
          attempts += 1
          raise Substack::Client::Error.new('Substack API 400: too long', param: 'draft_subtitle') if attempts == 1
        end
      end

      it 'retries with a freshly-rendered subtitle instead of failing the sync' do
        sync
        expect(client).to have_received(:update_draft).twice
      end
    end

    it 'does not publish while it is still a draft' do
      allow(client).to receive(:publish_draft)
      sync
      expect(client).to_not have_received(:publish_draft)
    end

    describe 'navigation sync' do
      it 'triggers a nav sync after rebuilding the pages' do
        sync
        expect(Substack::NavSyncer).to have_received(:execute).with(client: client, config: config, page_count: 1)
      end

      it 'still completes the rebuild when the nav sync fails' do
        allow(Substack::NavSyncer).to receive(:execute).and_raise(StandardError, 'cloudflare')
        expect { sync }.to_not raise_error
        expect(client).to have_received(:update_draft).with(555, anything)
      end
    end

    context 'with a cover image on the first review' do
      let!(:first) { quote(quotation: 'first', post_title: 'Cover Post', post_image_url: 'https://cdn/img.jpg') }

      it 'opens the page with a standard-width captioned banner image' do
        sync
        banner = body_doc['content'].first
        expect(banner['type']).to eq 'captionedImage'
        image = banner['content'].find { |n| n['type'] == 'image2' }
        expect(image['attrs']).to include('src' => 'https://cdn/img.jpg', 'imageSize' => 'normal', 'resizeWidth' => 728)
      end

      it 'captions the banner with the post title' do
        sync
        caption = body_doc['content'].first['content'].find { |n| n['type'] == 'caption' }
        expect(caption['content'][0]['text']).to eq 'Cover Post'
      end

      it 'omits the banner when the first review has no cover image' do
        first.update!(post_image_url: nil)
        sync
        expect(body_doc['content'].first['type']).to_not eq 'captionedImage'
      end
    end

    context 'when a previous sync already added a banner and intro' do
      let!(:first) { quote(quotation: 'first', post_title: 'Cover', post_image_url: 'https://cdn/new.jpg') }
      let(:intro)  { { 'type' => 'paragraph', 'content' => [{ 'type' => 'text', 'text' => 'Welcome.' }] } }
      let(:stale_banner) { { 'type' => 'captionedImage', 'content' => [{ 'type' => 'image2', 'attrs' => { 'src' => 'https://cdn/old.jpg' } }] } }
      let(:existing) { { 'type' => 'doc', 'content' => [stale_banner, intro] + Substack::QuotationBlock.build(first) } }

      before do
        allow(client).to receive(:get_draft).with(555)
          .and_return('draft_title' => 'Reviews', 'draft_subtitle' => '', 'is_published' => false,
                      'draft_body' => JSON.generate(existing))
      end

      it 'rebuilds a single banner from the current cover, not the stale one' do
        sync
        images = body_doc['content'].select { |b| b['type'] == 'captionedImage' }
        expect(images.size).to eq 1
        expect(images.first['content'].find { |n| n['type'] == 'image2' }['attrs']['src']).to eq 'https://cdn/new.jpg'
      end

      it 'preserves the manually-authored intro' do
        sync
        expect(body_doc['content']).to include(intro)
      end
    end
  end

  context 'when the page is already published' do
    before do
      quote
      config.update!(reviews_draft_id: 555)
      allow(client).to receive(:get_draft)
        .and_return('draft_title' => 'Reviews', 'draft_subtitle' => '', 'is_published' => true)
      allow(client).to receive(:update_draft)
      allow(client).to receive(:publish_draft)
      allow(Substack::QuotationEmbed).to receive(:execute).and_return(nil)
    end

    it 'never publishes it' do
      sync
      expect(client).to_not have_received(:publish_draft)
    end

    it 'queues the page for a manual publish' do
      sync
      expect(SubstackPendingPublish.find_by(draft_id: 555).title).to eq 'Reviews page 1'
    end
  end

  context 'when the pool spans more than one page' do
    # PER_PAGE = 2, three quotations → page 1 gets two, page 2 gets one.
    let(:bodies) { {} }

    before do
      config.update!(reviews_draft_id: 555, publication_host: 'mikeyclarke.substack.com', reviews_page_size: 2)
      quote(quotation: 'one').update!(position: 0)
      quote(quotation: 'two').update!(position: 1)
      quote(quotation: 'three').update!(position: 2)
      allow(client).to receive(:get_draft).with(555)
        .and_return('draft_title' => 'Reviews', 'draft_subtitle' => '', 'is_published' => true, 'slug' => 'reviews')
      allow(client).to receive(:get_draft).with(556)
        .and_return('draft_title' => 'Reviews Page 2', 'draft_subtitle' => '', 'is_published' => true, 'slug' => 'reviews-page-2')
      allow(client).to receive(:create_draft).and_return('id' => 556)
      allow(client).to receive(:publish_draft)
      allow(client).to receive(:update_draft) do |id, attrs|
        bodies[id] = JSON.parse(attrs[:draft_body])['content'] if attrs[:draft_body]
      end
      allow(Substack::QuotationEmbed).to receive(:execute).and_return(nil)
    end

    it 'auto-creates the second page titled "Reviews Page 2"' do
      sync
      expect(client).to have_received(:create_draft).with(hash_including(title: 'Reviews Page 2')).once
    end

    it 'slugs the new page "reviews-page-2"' do
      sync
      expect(client).to have_received(:update_draft).with(556, hash_including(slug: 'reviews-page-2'))
    end

    it 'never publishes, not even the newly created page' do
      sync
      expect(client).to_not have_received(:publish_draft)
    end

    it 'queues every page for a manual publish' do
      sync
      expect(SubstackPendingPublish.pluck(:draft_id, :title))
        .to contain_exactly([555, 'Reviews page 1'], [556, 'Reviews page 2'])
    end

    it 'records the new page id in the config' do
      sync
      expect(config.reload.reviews_extra_draft_ids).to eq [556]
    end

    it "stamps each page's content fingerprint" do
      sync
      expect(config.reload.reviews_page_fingerprints.keys).to contain_exactly('1', '2')
    end

    it 'leaves both pages unchanged afterwards' do
      sync
      groups = config.reload.reviews_page_groups
      expect([1, 2].map { |n| config.reviews_page_changed?(n, groups[n - 1], 2) }).to eq [false, false]
    end

    context 'syncing one page' do
      subject(:sync) { described_class.execute(client: client, config: config, page: 2) }

      before { config.update!(reviews_extra_draft_ids: [556]) }

      it 'writes only that page' do
        sync
        expect(bodies.keys).to eq [556]
        expect(client).to_not have_received(:update_draft).with(555, anything)
      end

      it 'still links every page in its nav' do
        sync
        nav = bodies[556].find { |b| b['type'] == 'paragraph' && b.dig('content', 0, 'text') == 'Reviews page: ' }
        expect(nav['content'].filter_map { |n| n.dig('marks', 0, 'attrs', 'href') })
          .to eq ['https://mikeyclarke.substack.com/p/reviews']
      end

      it 'queues only that page for a manual publish' do
        sync
        expect(SubstackPendingPublish.pluck(:draft_id)).to eq [556]
      end

      it 'stamps only that page' do
        sync
        expect(config.reload.reviews_page_fingerprints.keys).to eq ['2']
      end

      it 'leaves a never-published page 2+ unpublished, queued for a manual publish' do
        allow(client).to receive(:get_draft).with(556)
          .and_return('draft_title' => 'Reviews Page 2', 'draft_subtitle' => '', 'is_published' => false, 'slug' => 'reviews-page-2')
        sync
        expect(client).to_not have_received(:publish_draft)
        expect(SubstackPendingPublish.pluck(:draft_id)).to eq [556]
      end
    end

    context 'syncing page 1 while page 2 has quotations waiting but has never been synced' do
      subject(:sync) { described_class.execute(client: client, config: config, page: 1) }

      def page_numbers(blocks)
        nav = blocks.find { |b| b['type'] == 'paragraph' && b.dig('content', 0, 'text') == 'Reviews page: ' }
        nav && nav['content'].map { |n| n['text'] }.grep(/\A\d+\z/)
      end

      it 'doesn’t create page 2' do
        sync
        expect(client).to_not have_received(:create_draft)
        expect(config.reload.reviews_extra_draft_ids).to be_blank
      end

      it 'gives page 1 no page list, as it’s the only page anyone can open' do
        sync
        expect(page_numbers(bodies[555])).to be_nil
      end

      it 'tells the nav bar there is one page' do
        sync
        expect(Substack::NavSyncer).to have_received(:execute).with(hash_including(page_count: 1))
      end

      context 'once page 2 exists' do
        before { config.update!(reviews_extra_draft_ids: [556]) }

        it 'lists both pages' do
          sync
          expect(page_numbers(bodies[555])).to eq %w[1 2]
        end
      end
    end

    context 'syncing page 2 for the first time' do
      subject(:sync) { described_class.execute(client: client, config: config, page: 2) }

      it 'creates it, and lists it in its own page list' do
        sync
        expect(client).to have_received(:create_draft).once
        nav = bodies[556].find { |b| b['type'] == 'paragraph' && b.dig('content', 0, 'text') == 'Reviews page: ' }
        expect(nav['content'].map { |n| n['text'] }.grep(/\A\d+\z/)).to eq %w[1 2]
      end

      it 'stamps it with the new page count, so the admin flags page 1 to gain it' do
        sync
        expect(config.reload.reviews_page_fingerprints['2'])
          .to eq SubstackQuotation.reviews_page_fingerprint(config.reviews_page_groups[1], 2)
      end
    end

    context 'syncing a page beyond the last' do
      subject(:sync) { described_class.execute(client: client, config: config, page: 3) }

      it 'does nothing' do
        sync
        expect(client).to_not have_received(:update_draft)
      end
    end

    it 'titles the two pages in order' do
      sync
      expect(client).to have_received(:update_draft).with(555, hash_including(draft_title: 'Sexyverse Advice Reviews Page 1'))
      expect(client).to have_received(:update_draft).with(556, hash_including(draft_title: 'Sexyverse Advice Reviews Page 2'))
    end

    it 'puts two reviews on page 1 and one on page 2' do
      sync
      expect(bodies[555].count { |b| b['type'] == 'blockquote' }).to eq 2
      expect(bodies[556].count { |b| b['type'] == 'blockquote' }).to eq 1
    end

    it 'distributes reviews in stored position order' do
      sync
      page1_quotes = bodies[555].select { |b| b['type'] == 'blockquote' }
        .map { |b| b['content'][0]['content'][0]['text'] }
      expect(page1_quotes).to eq ['“one”', '“two”']
    end

    it 'opens and closes each page with a centred pagination nav, then the disclaimer' do
      sync
      first, last = bodies[555].first, bodies[555][-2]
      expect(bodies[555].last).to eq described_class::DISCLAIMER
      expect([first, last].map { |b| b['type'] }).to eq %w[paragraph paragraph]
      expect([first, last].map { |b| b.dig('attrs', 'textAlign') }).to eq %w[center center]
    end

    it 'prefixes the pagination nav with "Reviews page: "' do
      sync
      expect(bodies[555].first['content'].first['text']).to eq 'Reviews page: '
    end

    it 'bolds the current page and links the others in the nav' do
      sync
      nav = bodies[555].first['content'].reject { |n| n['text'].strip.empty? }
      current = nav.find { |n| n['text'] == '1' }
      other   = nav.find { |n| n['text'] == '2' }
      expect(current['marks'].map { |m| m['type'] }).to eq %w[strong]
      expect(other['marks'].find { |m| m['type'] == 'link' }.dig('attrs', 'href'))
        .to eq 'https://mikeyclarke.substack.com/p/reviews-page-2'
    end

    context 'with a subscribe CTA configured' do
      before do
        config.update!(footer_json: [
          { 'type' => 'syncIf', 'attrs' => { 'tag' => 'Shite Advice' }, 'content' => [
            { 'type' => 'heading', 'attrs' => { 'level' => 3 },
              'content' => [{ 'type' => 'text', 'text' => 'Bullshit Emeritus: SUBSCRIBE' }] }
          ] }
        ])
      end

      it 'appends the CTA below the bottom pagination nav on every page' do
        sync
        expect(bodies[555].last['type']).to eq 'heading'
        expect(bodies[556].last['type']).to eq 'heading'
      end
    end
  end

  context 'with banners across multiple pages' do
    let(:bodies) { {} }

    before do
      config.update!(reviews_draft_id: 555, publication_host: 'mikeyclarke.substack.com', reviews_page_size: 2)
      quote(quotation: 'one',   post_title: 'First Post',  post_image_url: 'https://cdn/1.jpg').update!(position: 0)
      quote(quotation: 'two',   post_title: 'Second Post', post_image_url: 'https://cdn/2.jpg').update!(position: 1)
      quote(quotation: 'three', post_title: 'Third Post',  post_image_url: 'https://cdn/3.jpg').update!(position: 2)
      allow(client).to receive(:get_draft).with(555)
        .and_return('draft_subtitle' => '', 'is_published' => true, 'slug' => 'reviews')
      allow(client).to receive(:get_draft).with(556)
        .and_return('draft_subtitle' => '', 'is_published' => true, 'slug' => 'reviews-page-2')
      allow(client).to receive(:create_draft).and_return('id' => 556)
      allow(client).to receive(:publish_draft)
      allow(client).to receive(:update_draft) do |id, attrs|
        bodies[id] = JSON.parse(attrs[:draft_body])['content'] if attrs[:draft_body]
      end
      allow(Substack::QuotationEmbed).to receive(:execute).and_return(nil)
    end

    it 'puts the banner before the top pagination nav on page 1' do
      sync
      expect(bodies[555][0]['type']).to eq 'captionedImage'
      expect(bodies[555][1]).to include('type' => 'paragraph', 'attrs' => hash_including('textAlign' => 'center'))
    end

    it "banners page 1 with its first review's cover and title" do
      sync
      banner = bodies[555][0]
      expect(banner['content'].find { |n| n['type'] == 'image2' }['attrs']['src']).to eq 'https://cdn/1.jpg'
      expect(banner['content'].find { |n| n['type'] == 'caption' }['content'][0]['text']).to eq 'First Post'
    end

    it "banners page 2 with its own first review's cover and title" do
      sync
      banner = bodies[556][0]
      expect(banner['content'].find { |n| n['type'] == 'image2' }['attrs']['src']).to eq 'https://cdn/3.jpg'
      expect(banner['content'].find { |n| n['type'] == 'caption' }['content'][0]['text']).to eq 'Third Post'
    end
  end

  context 'with a page-1 intro repeated on every page' do
    let(:bodies) { {} }
    let(:intro)  { { 'type' => 'paragraph', 'content' => [{ 'type' => 'text', 'text' => 'People say such wonderful things.' }] } }

    before do
      config.update!(reviews_draft_id: 555, publication_host: 'mikeyclarke.substack.com', reviews_page_size: 2)
      lead = quote(quotation: 'one')
      lead.update!(position: 0)
      quote(quotation: 'two').update!(position: 1)
      quote(quotation: 'three').update!(position: 2)
      existing = { 'type' => 'doc', 'content' => [intro] + Substack::QuotationBlock.build(lead) }
      allow(client).to receive(:get_draft).with(555)
        .and_return('draft_subtitle' => '', 'is_published' => true, 'slug' => 'reviews', 'draft_body' => JSON.generate(existing))
      allow(client).to receive(:get_draft).with(556)
        .and_return('draft_subtitle' => '', 'is_published' => true, 'slug' => 'reviews-page-2')
      allow(client).to receive(:create_draft).and_return('id' => 556)
      allow(client).to receive(:publish_draft)
      allow(client).to receive(:update_draft) do |id, attrs|
        bodies[id] = JSON.parse(attrs[:draft_body])['content'] if attrs[:draft_body]
      end
      allow(Substack::QuotationEmbed).to receive(:execute).and_return(nil)
    end

    it 'keeps the intro on page 1' do
      sync
      expect(bodies[555]).to include(intro)
    end

    it 'repeats the intro on page 2' do
      sync
      expect(bodies[556]).to include(intro)
    end

    describe 'review numbering' do
      def numbers(blocks)
        blocks.select { |b| b['type'] == 'heading' && b.dig('attrs', 'level') == 4 }
          .map { |b| b['content'].first['text'] }.grep(/\A#\d+\z/)
      end

      before { sync }

      it { expect(numbers(bodies[555])).to eq %w[#1 #2] }
      it { expect(numbers(bodies[556])).to eq %w[#3] }
    end

    context 'when syncing only page 2' do
      subject(:sync) { described_class.execute(client: client, config: config, page: 2) }

      before do
        allow(client).to receive(:get_draft).with(556)
          .and_return('draft_subtitle' => '', 'is_published' => true, 'slug' => 'reviews-page-2')
        config.update!(reviews_extra_draft_ids: [556])
        sync
      end

      it 'still numbers on from page 1' do
        expect(bodies[556].find { |b| b['type'] == 'heading' && b.dig('attrs', 'level') == 4 }['content'].first['text']).to eq '#3'
      end
    end
  end

  context 'when the subtitle variables leave the reviews\' thanks a gap' do
    before do
      config.update!(reviews_draft_id: 555)
      config.update_column(:subtitle_variables_json, { compliment: %w[spiffy] }.to_json)
      quote
    end

    it 'raises before reading, creating or writing any page' do
      expect(client).to_not receive(:get_draft)
      expect(client).to_not receive(:create_draft)
      expect(client).to_not receive(:update_draft)
      expect { sync }.to raise_error(Substack::SubtitleTemplate::MissingVariables, /need at least 2 “compliment” values/)
    end
  end

  context 'without a configured draft id' do
    before { config.update!(reviews_draft_id: nil) }

    it 'does nothing' do
      expect(client).to_not receive(:get_draft)
      sync
    end
  end

  context 'with an empty pool' do
    before do
      config.update!(reviews_draft_id: 555)
      allow(client).to receive(:get_draft)
        .and_return('draft_title' => 'Reviews', 'draft_subtitle' => '', 'is_published' => false)
      allow(client).to receive(:update_draft)
    end

    it 'writes a document holding just the disclaimer' do
      sync
      expect(body_doc['content']).to eq([described_class::DISCLAIMER])
    end

    it 'doesn’t mistake the last sync’s disclaimer for intro, and repeat it' do
      allow(client).to receive(:get_draft).and_return(
        'draft_title' => 'Reviews', 'draft_subtitle' => '', 'is_published' => false,
        'draft_body' => { 'type' => 'doc', 'content' => [described_class::DISCLAIMER] }.to_json
      )
      sync
      expect(body_doc['content']).to eq([described_class::DISCLAIMER])
    end
  end
end
