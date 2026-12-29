# frozen_string_literal: true

require 'rails_helper'

RSpec.describe Substack::PostSyncer do
  subject(:sync) { described_class.execute(post_id: post.id, client: client, config: config) }

  let!(:site) { create :site }
  let!(:layout) { create :layout, site: site }
  let!(:post) { create :post, site: site, layout: layout }
  let!(:substack_category) { create :category, site: site, label: 'Substack' }
  let(:client) { instance_double(Substack::Client) }
  let(:footer) { [{ 'type' => 'syncOriginalLink' }, { 'type' => 'button', 'attrs' => { 'text' => 'Subscribe now' } }] }
  let(:tags) { [{ 'name' => 'writing', 'id' => 't1' }, { 'name' => 'comedy', 'id' => 't2' }] }
  let(:section_attrs) { {} }
  let(:config) do
    instance_double(SubstackSyncConfig, author_id: 42, publication_host: 'pub.substack.com',
                                        subtitle_for: 'The fixed subtitle', footer_json: footer, default_tags: tags,
                                        category_label: 'Substack', 'quotations?': true, 'free_only?': false,
                                        section_attrs_for: section_attrs, ensure_subtitle_variables!: nil)
  end

  def substack_categorization
    post.categorizations.joins(:category).find_by(comfy_cms_categories: { label: 'Substack' })
  end

  def link!(url:, data:)
    create :categorization, category: substack_category, categorized: post, url: url, data: data
  end

  before do
    post.update_column(:content_cache, '<p>Body</p>')
    allow(client).to receive(:update_draft)
    allow(client).to receive(:add_tag)
    allow(client).to receive_messages(publication_tags: [], post_tag_ids: [])
  end

  describe 'the post’s own tags' do
    before do
      allow(client).to receive(:publication_tags).and_return([{ 'id' => 'u-sharks', 'name' => 'sharks' }])
      allow(client).to receive(:create_draft).and_return('id' => 555, 'is_published' => false, 'slug' => nil)
      BlogPostTag.without_mirror { post.tags << Tag.create!(name: 'sharks') }
    end

    it 'go on a new draft' do
      sync
      expect(client).to have_received(:add_tag).with(555, 'u-sharks')
    end

    it 'go on a post already on Substack' do
      link!(url: 'https://pub.substack.com/publish/post/778', data: { 'id' => 778 })
      allow(client).to receive(:get_draft).and_return('id' => 778, 'is_published' => false, 'slug' => nil)
      sync
      expect(client).to have_received(:add_tag).with(778, 'u-sharks')
    end

    it 'never fail the sync' do
      allow(client).to receive(:post_tag_ids).and_raise(Substack::Client::Error, 'boom')
      expect(sync).to eq 555
    end
  end

  describe 'when the subtitle variables leave a gap' do
    before do
      allow(config).to receive(:ensure_subtitle_variables!)
        .and_raise(Substack::SubtitleTemplate::MissingVariables, 'no compliments')
    end

    it 'raises before writing a draft' do
      expect(client).to_not receive(:create_draft)
      expect { sync }.to raise_error(Substack::SubtitleTemplate::MissingVariables)
      expect(client).to_not have_received(:update_draft)
    end
  end

  describe 'a post with no Substack link' do
    before { allow(client).to receive(:create_draft).and_return('id' => 555, 'is_published' => false, 'slug' => nil) }

    it 'creates a draft with the configured subtitle' do
      sync
      expect(client).to have_received(:create_draft).with(hash_including(title: post.title, subtitle: 'The fixed subtitle'))
    end

    it 'sets the new draft slug to the Comfy post slug' do
      post.update_column(:slug, 'my-post-slug')
      sync
      expect(client).to have_received(:update_draft).with(555, hash_including(slug: 'my-post-slug'))
    end

    it 'normalises the slug to Substack’s charset' do
      post.update_column(:slug, 'My_Post')
      sync
      expect(client).to have_received(:update_draft).with(555, hash_including(slug: 'my-post'))
    end

    it 'skips the slug when it is too short for Substack' do
      post.update_column(:slug, '3')
      sync
      expect(client).to_not have_received(:update_draft)
    end

    it 'sends the byline built from the configured author id' do
      sync
      expect(client).to have_received(:create_draft).with(hash_including(bylines: [{ id: 42, is_guest: false }]))
    end

    describe 'a draft_subtitle rejection' do
      before do
        attempts = 0
        allow(client).to receive(:create_draft) do
          attempts += 1
          raise Substack::Client::Error.new('Substack API 400: too long', param: 'draft_subtitle') if attempts == 1

          { 'id' => 555, 'is_published' => false, 'slug' => nil }
        end
      end

      it 'retries with a freshly-rendered subtitle instead of failing the sync' do
        sync
        expect(client).to have_received(:create_draft).twice
      end
    end

    it 'defaults a new draft to the everyone audience' do
      sync
      expect(client).to have_received(:create_draft).with(hash_including(audience: 'everyone'))
    end

    it 'creates a paid draft when a free post has a paywall' do
      post.update_column(:content_cache, '<p>Free</p><hr class="paywall"><p>Paid</p>')
      sync
      expect(client).to have_received(:create_draft).with(hash_including(audience: 'only_paid'))
    end

    it 'creates a paid draft when the post is marked paid' do
      post.update_column(:substack_audience, 'only_paid')
      sync
      expect(client).to have_received(:create_draft).with(hash_including(audience: 'only_paid'))
    end

    it 'resolves the template Original link to the canonical post url' do
      sync
      expect(client).to have_received(:create_draft) do |args|
        heading = args[:body_doc]['content'].find { |b| b['type'] == 'heading' && b.dig('attrs', 'level') == 5 }
        expect(heading['content'].last['marks'].first['attrs']['href']).to eq post.url.sub(%r{\A//}, 'https://')
      end
    end

    it 'passes the template’s literal footer blocks through' do
      sync
      expect(client).to have_received(:create_draft) { |args| expect(args[:body_doc]['content'].last).to eq(footer.last) }
    end

    it 'creates a Substack categorization storing the draft id' do
      sync
      expect(substack_categorization.data['id']).to eq 555
    end

    it 'stores the draft editor URL on the categorization' do
      sync
      expect(substack_categorization.url).to eq 'https://pub.substack.com/publish/post/555'
    end

    it 'assigns each configured default tag to the new post' do
      sync
      expect(client).to have_received(:add_tag).with(555, 't1')
      expect(client).to have_received(:add_tag).with(555, 't2')
    end

    it 'returns the new draft id' do
      expect(sync).to eq 555
    end
  end

  describe 'a source post that bakes its own Original link into the body' do
    before do
      post.update_column(:content_cache,
        '<p><em>Original: </em><a href="http://old/stale">http://old/stale</a></p><p>Body</p>')
      allow(client).to receive(:create_draft).and_return('id' => 1, 'is_published' => false, 'slug' => nil)
    end

    def original_blocks(doc)
      doc['content'].select do |b|
        next false unless %w[paragraph heading].include?(b['type'])

        b['content'].to_a.map { |n| n['text'] }.join.strip.match?(/\AOriginal:/i)
      end
    end

    it 'keeps exactly one Original block' do
      sync
      expect(client).to have_received(:create_draft) { |args| expect(original_blocks(args[:body_doc]).size).to eq 1 }
    end

    it 'the surviving Original block is the canonical h5 pointing at post.url' do
      sync
      expect(client).to have_received(:create_draft) do |args|
        block = original_blocks(args[:body_doc]).first
        expect(block['attrs']['level']).to eq 5
        expect(block['content'].last['marks'].first['attrs']['href']).to eq post.url.sub(%r{\A//}, 'https://')
      end
    end
  end

  describe 'a post linked to a published Substack post' do
    let!(:categorization) { link!(url: 'https://pub.substack.com/p/old-slug', data: { 'id' => 778 }) }

    before do
      allow(client).to receive(:get_draft).with(778).and_return('id' => 778, 'is_published' => true, 'slug' => 'live-slug')
      allow(client).to receive(:update_draft)
      allow(client).to receive(:publish_draft)
      allow(client).to receive(:create_draft)
    end

    it 'updates the draft by id' do
      sync
      expect(client).to have_received(:update_draft).with(778, hash_including(:draft_body, draft_title: post.title, should_send_email: false))
    end

    it 'never publishes the edits' do
      sync
      expect(client).to_not have_received(:publish_draft)
    end

    it 'queues the post for a manual publish' do
      sync
      expect(SubstackPendingPublish.find_by(draft_id: 778).title).to eq post.title
    end

    it 'never re-slugs a published post' do
      post.update_column(:slug, 'a-new-slug')
      sync
      expect(client).to_not have_received(:update_draft).with(anything, hash_including(:slug))
    end

    it 'reconciles the categorization URL to the canonical public URL' do
      sync
      expect(categorization.reload.url).to eq 'https://pub.substack.com/p/live-slug'
    end

    it 'never creates a parallel draft' do
      sync
      expect(client).to_not have_received(:create_draft)
    end

    it 'returns the post id' do
      expect(sync).to eq 778
    end
  end

  describe 'a post linked to an unpublished draft' do
    let!(:categorization) { link!(url: 'https://pub.substack.com/publish/post/900', data: { 'id' => 900 }) }

    before do
      allow(client).to receive(:get_draft).with(900).and_return('id' => 900, 'is_published' => false, 'slug' => nil)
      allow(client).to receive(:update_draft)
      allow(client).to receive(:publish_draft)
    end

    it 'updates the draft' do
      sync
      expect(client).to have_received(:update_draft).with(900, hash_including(:draft_body))
    end

    it 'upgrades a paywalled free post to paid on update' do
      post.update_column(:content_cache, '<p>Free</p><hr class="paywall"><p>Paid</p>')
      sync
      expect(client).to have_received(:update_draft).with(900, hash_including(audience: 'only_paid'))
    end

    it 'mirrors the post audience on update' do
      post.update_column(:substack_audience, 'only_paid')
      sync
      expect(client).to have_received(:update_draft).with(900, hash_including(audience: 'only_paid'))
    end

    it 'does not auto-publish' do
      sync
      expect(client).to_not have_received(:publish_draft)
    end

    it 're-slugs the still-draft post to the Comfy slug' do
      post.update_column(:slug, 'draft-slug')
      sync
      expect(client).to have_received(:update_draft).with(900, hash_including(slug: 'draft-slug'))
    end

    describe 'a draft_subtitle rejection' do
      before do
        attempts = 0
        allow(client).to receive(:update_draft) do |_id, attrs|
          if attrs.key?(:draft_body)
            attempts += 1
            raise Substack::Client::Error.new('Substack API 400: too long', param: 'draft_subtitle') if attempts == 1
          end
        end
      end

      it 'retries the content update with a freshly-rendered subtitle' do
        sync
        expect(client).to have_received(:update_draft).with(900, hash_including(:draft_body)).twice
      end
    end

    it 'keeps the draft editor URL' do
      sync
      expect(categorization.reload.url).to eq 'https://pub.substack.com/publish/post/900'
    end
  end

  describe 'a Substack categorization that has no id and no published URL' do
    let!(:categorization) { link!(url: '', data: {}) }

    before { allow(client).to receive(:create_draft).and_return('id' => 42, 'is_published' => false, 'slug' => nil) }

    it 'populates the existing categorization rather than duplicating it' do
      sync
      expect(post.categorizations.joins(:category).where(comfy_cms_categories: { label: 'Substack' }).count).to eq 1
    end

    it 'records the new draft id on it' do
      sync
      expect(categorization.reload.data['id']).to eq 42
    end
  end

  describe 'a legacy categorization with a published URL but no stored id' do
    let!(:categorization) { link!(url: 'https://pub.substack.com/p/legacy', data: {}) }

    before do
      allow(client).to receive(:get_post).with('https://pub.substack.com/p/legacy')
        .and_return('id' => 654, 'is_published' => true, 'slug' => 'legacy')
      allow(client).to receive(:get_draft).with(654).and_return('id' => 654, 'is_published' => true, 'slug' => 'legacy')
      allow(client).to receive(:update_draft)
      allow(client).to receive(:publish_draft)
      allow(client).to receive(:create_draft)
    end

    it 'resolves the id from the URL and edits in place' do
      sync
      expect(client).to have_received(:update_draft).with(654, anything)
    end

    it 'backfills the resolved id onto the categorization' do
      sync
      expect(categorization.reload.data['id']).to eq 654
    end

    it 'does not create a parallel draft' do
      sync
      expect(client).to_not have_received(:create_draft)
    end
  end

  describe 'image handling' do
    before do
      post.update_column(:content_cache, '<p><img src="http://ex.com/a.jpg"></p>')
      stub_request(:get, 'http://ex.com/a.jpg').to_return(status: 200, body: 'BYTES', headers: { 'Content-Type' => 'image/jpeg' })
      allow(client).to receive(:upload_image).and_return('https://cdn/x.jpg')
      allow(client).to receive(:create_draft).and_return('id' => 1, 'is_published' => false, 'slug' => nil)
    end

    it 'uploads the image as a data URI' do
      sync
      expect(client).to have_received(:upload_image).with(%r{\Adata:image/jpeg;base64,})
    end

    it 'references the returned CDN url in the draft body' do
      sync
      expect(client).to have_received(:create_draft) do |args|
        expect(args[:body_doc].to_json).to include('https://cdn/x.jpg')
      end
    end
  end

  describe 'the random quotation widget' do
    before { allow(client).to receive(:create_draft).and_return('id' => 1, 'is_published' => false, 'slug' => nil) }

    context 'with a leading image' do
      before do
        post.update_column(:content_cache, '<p><img src="http://ex.com/a.jpg"></p><p>Body</p>')
        stub_request(:get, 'http://ex.com/a.jpg').to_return(status: 200, body: 'BYTES', headers: { 'Content-Type' => 'image/jpeg' })
        allow(client).to receive(:upload_image).and_return('https://cdn/x.jpg')
        SubstackQuotation.create!(quotation: 'q', comment_url: 'https://x/comment/1', post_title: 'P', post_url: 'https://x/p',
                                  substack_user: create(:substack_user, name: 'A', handle: 'a'), previewable: true)
        SubstackSyncConfig.instance.update!(reviews_draft_id: 555) # Reviews page 1 exists
      end

      it 'inserts the widget ahead of the leading image' do
        sync
        expect(client).to have_received(:create_draft) do |args|
          types = args[:body_doc]['content'].map { |b| b['type'] }
          expect(types.first(2)).to eq %w[calloutBlock captionedImage]
        end
      end

      it 'renders the quote, review link, and author mention as one line in a Callout Block with no embed card' do
        sync
        expect(client).to have_received(:create_draft) do |args|
          widget = args[:body_doc]['content'][0]
          expect(widget['type']).to eq 'calloutBlock'
          line = widget['content'][0]['content']
          expect(line.map { |n| n['text'] || n.dig('attrs', 'name') }).to eq ['“q”', ' ', '🔗', ' — ', 'A']
          expect(line.last['type']).to eq 'substack_mentions'
          expect(widget['content'][0]['content'][2].dig('marks', 0, 'attrs', 'href')).to include '/p/reviews?open=false#%C2%A71'
        end
      end

      it 'includes no post-embed card' do
        sync
        expect(client).to have_received(:create_draft) do |args|
          expect(args[:body_doc]['content'].none? { |b| b['type'] == 'digestPostEmbed' }).to be true
        end
      end
    end

    context 'with no leading image' do
      before do
        SubstackQuotation.create!(quotation: 'q', comment_url: 'https://x/comment/1', post_title: 'P', post_url: 'https://x/p',
                                  substack_user: create(:substack_user, name: 'A', handle: 'a'), previewable: true)
      end

      it 'inserts the widget at the very top' do
        sync
        expect(client).to have_received(:create_draft) { |args| expect(args[:body_doc]['content'].first['type']).to eq 'calloutBlock' }
      end
    end

    context 'with no previewable quotations yet' do
      it 'does not insert a widget' do
        sync
        expect(client).to have_received(:create_draft) do |args|
          expect(args[:body_doc]['content'].none? { |b| b['type'] == 'calloutBlock' }).to be true
        end
      end
    end

    context 'with a featurable quotation that is not marked previewable' do
      before do
        SubstackQuotation.create!(quotation: 'q', comment_url: 'https://x/comment/1', post_title: 'P', post_url: 'https://x/p',
                                  substack_user: create(:substack_user, name: 'A', handle: 'a'), previewable: false)
      end

      it 'does not insert a widget' do
        sync
        expect(client).to have_received(:create_draft) do |args|
          expect(args[:body_doc]['content'].none? { |b| b['type'] == 'calloutBlock' }).to be true
        end
      end
    end

    context 'when the post already has quotations left on it' do
      let!(:categorization) { link!(url: 'https://pub.substack.com/p/self', data: { 'id' => 1 }) }

      before do
        allow(client).to receive(:get_draft).with(1).and_return('id' => 1, 'is_published' => false, 'slug' => nil)
        allow(client).to receive(:update_draft)
        SubstackQuotation.create!(quotation: 'self quote', comment_url: 'https://x/comment/self', post_title: 'S',
                                  post_url: 'https://pub.substack.com/p/self', substack_user: create(:substack_user, name: 'A', handle: 'a'),
                                  previewable: true)
        SubstackQuotation.create!(quotation: 'other quote', comment_url: 'https://x/comment/other', post_title: 'O',
                                  post_url: 'https://pub.substack.com/p/other', substack_user: create(:substack_user, name: 'B', handle: 'b'),
                                  previewable: true)
      end

      it 'draws the widget from another post’s quotation' do
        sync
        expect(client).to have_received(:update_draft).with(1, hash_including(draft_body: include('other quote')))
      end

      it 'never draws the widget from the post it renders on' do
        sync
        expect(client).to_not have_received(:update_draft).with(1, hash_including(draft_body: include('self quote')))
      end
    end
  end

  describe 'a post filed into a Section' do
    let(:section_attrs) { { draft_section_id: 7, section_chosen: true } }

    it 'files a new draft into it' do
      allow(client).to receive(:create_draft).and_return('id' => 555, 'is_published' => false, 'slug' => nil)
      sync
      expect(client).to have_received(:update_draft).with(555, hash_including(draft_section_id: 7, section_chosen: true))
    end

    it 'files an existing draft into it on update' do
      link!(url: 'https://pub.substack.com/p/live', data: { 'id' => 778 })
      allow(client).to receive(:get_draft).with(778).and_return('id' => 778, 'is_published' => true, 'slug' => 'live')
      sync
      expect(client).to have_received(:update_draft).with(778, hash_including(:draft_body, draft_section_id: 7))
    end
  end

  describe 'a tech blog post' do
    subject(:sync) { described_class.execute(post_id: post.id, client: client) }

    let!(:work) do
      SubstackPublication.create!(key: 'work', name: 'WORK', category_label: 'Substack WORK', publication_host: 'work.substack.com',
                                  footer_json: [{ 'type' => 'syncQuotations', 'attrs' => { 'count' => 3 } },
                                                { 'type' => 'paragraph', 'content' => [{ 'type' => 'text', 'text' => 'Thanks' }] }])
    end
    let(:work_categorization) do
      post.categorizations.joins(:category).find_by(comfy_cms_categories: { label: 'Substack WORK' })
    end

    before do
      BlogPostTag.without_mirror { post.tags << Tag.create!(name: 'Tech') }
      SubstackSyncConfig.instance.update!(author_id: 42, publication_host: 'pub.substack.com')
      SubstackQuotation.create!(quotation: 'q', comment_url: 'https://x/comment/1', post_title: 'P', post_url: 'https://x/p',
                                substack_user: create(:substack_user, name: 'A', handle: 'a'), previewable: true)
      allow(client).to receive(:create_draft).and_return('id' => 555, 'is_published' => false, 'slug' => nil)
    end

    it 'syncs with its publication’s footer and no quotations' do
      sync
      expect(client).to have_received(:create_draft) do |args|
        expect(args[:body_doc]['content'].map { it['type'] }).to eq %w[paragraph paragraph]
        expect(args[:body_doc]['content'].last).to eq work.footer_json.last
      end
    end

    it 'goes out free, with no paywall, even when the post is paid' do
      post.update_columns(substack_audience: 'only_paid', content_cache: '<p>Free</p><hr class="paywall"><p>Paid</p>')
      sync
      expect(client).to have_received(:create_draft) do |args|
        expect(args[:audience]).to eq 'everyone'
        expect(args[:body_doc]['content'].map { it['type'] }).not_to include 'paywall'
      end
    end

    it 'records its copy as a Substack WORK categorization on the publication' do
      sync
      expect(work_categorization).to have_attributes(url: 'https://work.substack.com/publish/post/555', data: { 'id' => 555 })
    end

    it 'leaves a copy already on the main publication alone, making a new draft' do
      link!(url: 'https://pub.substack.com/p/old', data: { 'id' => 778 })
      sync
      expect(client).to have_received(:create_draft)
      expect(substack_categorization).to have_attributes(url: 'https://pub.substack.com/p/old', data: { 'id' => 778 })
    end

    it 'puts the draft on the needs-publishing list under its publication once live' do
      create :categorization, category: create(:category, site: site, label: 'Substack WORK'), categorized: post,
                              url: 'https://work.substack.com/p/live', data: { 'id' => 990 }
      allow(client).to receive(:get_draft).with(990).and_return('id' => 990, 'is_published' => true, 'slug' => 'live')
      sync
      expect(SubstackPendingPublish.find_by(draft_id: 990)).to have_attributes(publication_host: 'work.substack.com')
    end

    it 'adds none of the main publication’s default tags' do
      SubstackSyncConfig.instance.update!(default_tags: tags)
      sync
      expect(client).not_to have_received(:add_tag)
    end
  end
end
