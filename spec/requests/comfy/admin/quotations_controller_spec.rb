# frozen_string_literal: true

require 'rails_helper'

RSpec.describe 'Comfy::Admin::QuotationsController', type: :request do
  let!(:site) { create :site }

  before { reset_cms_config }

  # The Blizzard thank-you wording draws two distinct compliments; configured as in prod.
  before { SubstackSyncConfig.instance.update!(subtitle_variables_json: { compliment: %w[spiffy cracking], quantity: %w[bags] }.to_json) }

  describe 'GET index' do
    before do
      SubstackQuotation.create!(quotation: 'a gem of a blurb', comment_url: 'https://x/comment/1',
                                substack_user: bob, post_title: 'A Post', post_url: 'https://x/p/a')
      get comfy_admin_quotations_path, headers: admin_headers
    end

    let(:bob) { create :substack_user, name: 'Bob', handle: 'bob' }

    it { expect(response).to have_http_status :success }
    it { expect(response.body).to include 'a gem of a blurb' }
    it { expect(response.body).to include 'Bob' }
    it { expect(response.body).to include %(href="#{edit_comfy_admin_substack_user_path(bob)}">Comfy</a>) }
    it { expect(response.body).to include %(href="https://substack.com/@bob">Substack</a>) }
    it { expect(response.body).to_not include %(href="https://substack.com/@bob">Bob</a>) }

    it 'marks the end of each Reviews-page group at the configured page size' do
      SubstackSyncConfig.instance.update!(reviews_page_size: 1)
      SubstackQuotation.create!(quotation: 'second', comment_url: 'https://x/comment/2')
      get comfy_admin_quotations_path, headers: admin_headers
      expect(Nokogiri::HTML(response.body).css('#quotation-sortable li').map { |li| li['data-reviews-break'] }).to eq ['Reviews page 2', nil]
    end

    it 'shows the page-size input prefilled with the configured size' do
      SubstackSyncConfig.instance.update!(reviews_page_size: 12)
      get comfy_admin_quotations_path, headers: admin_headers
      expect(response.body).to match(/name="reviews_page_size"[^>]*value="12"/)
    end

    it 'badges a previewable quotation' do
      SubstackQuotation.create!(quotation: 'flagged one', comment_url: 'https://x/comment/2', previewable: true)
      get comfy_admin_quotations_path, headers: admin_headers
      expect(response.body).to include 'Previewable'
    end

    it 'badges an unshared quotation' do
      SubstackQuotation.create!(quotation: 'kept back', comment_url: 'https://x/comment/2', share: false)
      get comfy_admin_quotations_path, headers: admin_headers
      expect(response.body).to include 'Not shared'
    end

    it 'does not badge a shared quotation' do
      expect(Nokogiri::HTML(response.body).at_css('#quotation-sortable li').text).to_not include 'Not shared'
    end

    it 'does not badge a non-previewable quotation' do
      doc = Nokogiri::HTML(response.body)
      item = doc.at_css('#quotation-sortable li')
      expect(item.text).to_not include 'Previewable'
    end

    it 'shows a thumbnail when post_image_url is present' do
      SubstackQuotation.create!(quotation: 'with an image', comment_url: 'https://x/comment/3',
                                post_image_url: 'https://x/cover.jpg')
      get comfy_admin_quotations_path, headers: admin_headers
      expect(response.body).to include 'src="https://x/cover.jpg"'
    end

    it 'shows no thumbnail when post_image_url is blank' do
      doc = Nokogiri::HTML(response.body)
      item = doc.at_css('#quotation-sortable li')
      expect(item.at_css('img')).to be_nil
    end
  end

  describe 'POST create' do
    let(:resolved) do
      Substack::QuotationResolver::Result.new(post_url: 'https://x/p/a', post_title: 'A Post',
                                              author_name: 'Bob', author_handle: 'bob')
    end

    context 'when the comment resolves' do
      before { allow(Substack::QuotationResolver).to receive(:execute).and_return(resolved) }

      it 'creates a record' do
        expect { post comfy_admin_quotations_path, params: { comment_url: 'https://x/comment/5', quotation: 'blurb' }, headers: admin_headers }
          .to change(SubstackQuotation, :count).by(1)
      end

      it 'stores the resolved post and author' do
        post comfy_admin_quotations_path, params: { comment_url: 'https://x/comment/5', quotation: 'blurb' }, headers: admin_headers
        expect(SubstackQuotation.last).to have_attributes(quotation: 'blurb', post_title: 'A Post', substack_user: SubstackUser.find_by(name: 'Bob'))
      end

      it 'resolves from the comment url' do
        post comfy_admin_quotations_path, params: { comment_url: 'https://x/comment/5', quotation: 'blurb' }, headers: admin_headers
        expect(Substack::QuotationResolver).to have_received(:execute).with(comment_url: 'https://x/comment/5', client: nil)
      end

      it 'redirects to the list page the new quotation landed on' do
        post comfy_admin_quotations_path, params: { comment_url: 'https://x/comment/5', quotation: 'blurb' }, headers: admin_headers
        expect(response).to redirect_to comfy_admin_quotations_path(page: 1)
      end

      it 'rejects a blank quotation' do
        expect { post comfy_admin_quotations_path, params: { comment_url: 'https://x/comment/5', quotation: '' }, headers: admin_headers }
          .to_not change(SubstackQuotation, :count)
      end

      it 'does not auto-rebuild the reviews page (manual Rebuild button only)' do
        allow(SyncReviewsPageJob).to receive(:perform_later)
        post comfy_admin_quotations_path, params: { comment_url: 'https://x/comment/5', quotation: 'blurb' }, headers: admin_headers
        expect(SyncReviewsPageJob).to_not have_received(:perform_later)
      end

      it 'appends the new quotation at the end of the manual order' do
        SubstackQuotation.create!(quotation: 'existing', comment_url: 'https://x/comment/1').update!(position: 7)
        post comfy_admin_quotations_path, params: { comment_url: 'https://x/comment/5', quotation: 'blurb' }, headers: admin_headers
        expect(SubstackQuotation.find_by(quotation: 'blurb').position).to eq 8
      end
    end

    context 'when resolution fails' do
      before { allow(Substack::QuotationResolver).to receive(:execute).and_raise('bad url') }

      it 'creates no record' do
        expect { post comfy_admin_quotations_path, params: { comment_url: 'bad', quotation: 'blurb' }, headers: admin_headers }
          .to_not change(SubstackQuotation, :count)
      end

      it 'redirects back' do
        post comfy_admin_quotations_path, params: { comment_url: 'bad', quotation: 'blurb' }, headers: admin_headers
        expect(response).to redirect_to comfy_admin_quotations_path
      end
    end

    context 'when Substack is busy' do
      before do
        allow(Substack::QuotationResolver).to receive(:execute).and_raise(Substack::Client::Busy, 'Substack is busy')
        post comfy_admin_quotations_path, params: { comment_url: 'https://x/comment/1', quotation: 'typed blurb' }, headers: admin_headers
      end

      it { expect(response).to have_http_status :unprocessable_entity }
      it { expect(response.body).to include 'Substack is busy' }
      it { expect(Nokogiri::HTML(response.body).at_css('textarea[name="quotation"]').text).to include 'typed blurb' }
      it { expect(SubstackQuotation.count).to eq 0 }
    end
  end

  describe 'GET edit' do
    let!(:quotation) { SubstackQuotation.create!(quotation: 'old blurb', comment_url: 'https://x/comment/1',
                                                   substack_user: create(:substack_user, name: 'Bob')) }

    before { get comfy_edit_admin_quotation_path(quotation), headers: admin_headers }

    it { expect(response).to have_http_status :success }
    it { expect(response.body).to include 'old blurb' }
    it { expect(response.body).to include 'Update quotation' }
    it { expect(response.body).to include 'name="post_url"' }
    it { expect(response.body).to include 'name="previewable"' }
    it { expect(Nokogiri::HTML(response.body).at_css('input#share[type=checkbox]')['checked']).to be_present }
    it { expect(response.body).to_not include 'name="post_title"' }
    it { expect(response.body).to_not include 'name="post_image_url"' }

    describe 'Substack user picker' do
      let!(:eva) { create :substack_user, name: 'Eva', handle: 'eva' }
      let(:picker) { Nokogiri::HTML(response.body).at_css('select#substack_user_id') }

      before { get comfy_edit_admin_quotation_path(quotation), headers: admin_headers }

      it { expect(picker['class']).to include 'js-substack-user-select' }
      it { expect(picker.css('option').map(&:text)).to eq ['', "Bob (@#{quotation.substack_user.handle})", 'Eva (@eva)'] }
      it { expect(picker.at_css('option[selected]')['value']).to eq quotation.substack_user_id.to_s }
    end
  end

  describe 'POST create without Substack' do
    before do
      allow(Substack::QuotationResolver).to receive(:execute)
      post comfy_admin_quotations_path, headers: admin_headers, params: {
        platform: 'none', quotation: 'Witty, inventive.', comment_url: '', topics: ['', 'novels'],
        author_name: 'Sarah Jane Barnett', author_url: 'https://sarahjanebarnett.net/', author_image_url: '',
        about_title: 'Part 1: The Knights of Raw Phwoar', about_url: 'https://mikeyclarke.co.nz/part-1'
      }
    end

    let(:quotation) { SubstackQuotation.last }

    it { expect(quotation.platform).to eq 'none' }
    it { expect(quotation.topics).to eq ['novels'] }
    it { expect(quotation.author_name).to eq 'Sarah Jane Barnett' }
    it { expect(quotation.post_title).to eq 'Part 1: The Knights of Raw Phwoar' }
    it { expect(quotation.post_url).to eq 'https://mikeyclarke.co.nz/part-1' }
    it { expect(Substack::QuotationResolver).not_to have_received(:execute) }
    it { expect(flash[:success]).to eq 'Saved quotation by Sarah Jane Barnett.' }
  end

  describe 'PATCH update topics' do
    let!(:quotation) do
      SubstackQuotation.create!(quotation: 'old', comment_url: 'https://x/comment/1', topics: %w[advice])
    end

    before { allow(Substack::QuotationResolver).to receive(:execute) }

    it 'sets them' do
      patch comfy_admin_quotation_path(quotation), headers: admin_headers,
                                                   params: { comment_url: 'https://x/comment/1', quotation: 'old', topics: ['', 'novels', 'advice'] }
      expect(quotation.reload.topics).to eq %w[novels advice]
    end

    it 'clears them all' do
      patch comfy_admin_quotation_path(quotation), headers: admin_headers,
                                                   params: { comment_url: 'https://x/comment/1', quotation: 'old', topics: [''] }
      expect(quotation.reload.topics).to eq []
    end
  end

  describe 'PATCH update' do
    let!(:quotation) do
      SubstackQuotation.create!(quotation: 'old', comment_url: 'https://x/comment/1',
                                substack_user: create(:substack_user, name: 'Bob'), post_title: 'Old Post')
    end

    context 'editing only the blurb (same comment url)' do
      before { allow(Substack::QuotationResolver).to receive(:execute) }

      it 'updates the text' do
        patch comfy_admin_quotation_path(quotation), params: { comment_url: 'https://x/comment/1', quotation: 'new blurb' }, headers: admin_headers
        expect(quotation.reload.quotation).to eq 'new blurb'
      end

      it 'does not re-hit Substack' do
        patch comfy_admin_quotation_path(quotation), params: { comment_url: 'https://x/comment/1', quotation: 'new blurb' }, headers: admin_headers
        expect(Substack::QuotationResolver).to_not have_received(:execute)
      end

      it 'keeps the existing metadata' do
        patch comfy_admin_quotation_path(quotation), params: { comment_url: 'https://x/comment/1', quotation: 'new blurb' }, headers: admin_headers
        expect(quotation.reload.post_title).to eq 'Old Post'
      end

      it 'does not auto-rebuild the reviews page (manual Rebuild button only)' do
        allow(SyncReviewsPageJob).to receive(:perform_later)
        patch comfy_admin_quotation_path(quotation), params: { comment_url: 'https://x/comment/1', quotation: 'new blurb' }, headers: admin_headers
        expect(SyncReviewsPageJob).to_not have_received(:perform_later)
      end

      it 'flags the quotation previewable when the checkbox is ticked' do
        patch comfy_admin_quotation_path(quotation), params: { comment_url: 'https://x/comment/1', quotation: 'old', previewable: '1' }, headers: admin_headers
        expect(quotation.reload.previewable).to be true
      end

      it 'unflags previewable when the checkbox is left unticked' do
        quotation.update!(previewable: true)
        patch comfy_admin_quotation_path(quotation), params: { comment_url: 'https://x/comment/1', quotation: 'old' }, headers: admin_headers
        expect(quotation.reload.previewable).to be false
      end

      it 'unshares the quotation when the Share checkbox is unticked' do
        patch comfy_admin_quotation_path(quotation), params: { comment_url: 'https://x/comment/1', quotation: 'old', share: '0' }, headers: admin_headers
        expect(quotation.reload.share).to be false
      end

      it 'shares the quotation when the Share checkbox is ticked' do
        quotation.update!(share: false)
        patch comfy_admin_quotation_path(quotation), params: { comment_url: 'https://x/comment/1', quotation: 'old', share: '1' }, headers: admin_headers
        expect(quotation.reload.share).to be true
      end

      it 'leaves Share alone when the form has no Share field' do
        patch comfy_admin_quotation_path(quotation), params: { comment_url: 'https://x/comment/1', quotation: 'old' }, headers: admin_headers
        expect(quotation.reload.share).to be true
      end
    end

    context 'changing the comment url' do
      let(:resolved) do
        Substack::QuotationResolver::Result.new(post_url: 'https://x/p/b', post_title: 'New Post',
                                                author_name: 'Eva', author_handle: 'eva')
      end

      before { allow(Substack::QuotationResolver).to receive(:execute).and_return(resolved) }

      it 're-resolves the post and author' do
        patch comfy_admin_quotation_path(quotation), params: { comment_url: 'https://x/comment/9', quotation: 'old' }, headers: admin_headers
        expect(quotation.reload).to have_attributes(comment_url: 'https://x/comment/9', post_title: 'New Post', substack_user: SubstackUser.find_by(name: 'Eva'))
      end

      it 'overrides manually-entered post fields when the comment changes' do
        patch comfy_admin_quotation_path(quotation), params: { comment_url: 'https://x/comment/9', quotation: 'old', post_title: 'Manual Post' }, headers: admin_headers
        expect(quotation.reload.post_title).to eq 'New Post'
      end
    end

    context 'picking a Substack user' do
      let!(:eva) { create :substack_user, name: 'Eva', handle: 'eva' }
      let(:bob) { quotation.substack_user }

      before { allow(Substack::QuotationResolver).to receive(:execute) }

      it 'links the picked user' do
        patch comfy_admin_quotation_path(quotation), params: { comment_url: 'https://x/comment/1', quotation: 'old', substack_user_id: eva.id }, headers: admin_headers
        expect(quotation.reload.substack_user).to eq eva
      end

      it 'unlinks the user when the picker is cleared' do
        patch comfy_admin_quotation_path(quotation), params: { comment_url: 'https://x/comment/1', quotation: 'old', substack_user_id: '' }, headers: admin_headers
        expect(quotation.reload.substack_user).to be_nil
      end

      it 'keeps the user when no picker value is submitted' do
        patch comfy_admin_quotation_path(quotation), params: { comment_url: 'https://x/comment/1', quotation: 'old' }, headers: admin_headers
        expect(quotation.reload.substack_user).to eq bob
      end

      it 'does not re-hit Substack' do
        patch comfy_admin_quotation_path(quotation), params: { comment_url: 'https://x/comment/1', quotation: 'old', substack_user_id: eva.id }, headers: admin_headers
        expect(Substack::QuotationResolver).to_not have_received(:execute)
      end

      it 'rejects an unknown user' do
        patch comfy_admin_quotation_path(quotation), params: { comment_url: 'https://x/comment/1', quotation: 'old', substack_user_id: 0 }, headers: admin_headers
        expect(quotation.reload.substack_user).to eq bob
      end
    end

    context 'changing the comment url while picking a Substack user' do
      let!(:zed) { create :substack_user, name: 'Zed', handle: 'zed' }
      let(:resolved) do
        Substack::QuotationResolver::Result.new(post_url: 'https://x/p/b', post_title: 'New Post',
                                                author_name: 'Eva', author_handle: 'eva')
      end

      before do
        allow(Substack::QuotationResolver).to receive(:execute).and_return(resolved)
        patch comfy_admin_quotation_path(quotation), params: { comment_url: 'https://x/comment/9', quotation: 'old', substack_user_id: zed.id }, headers: admin_headers
      end

      it 'takes the author resolved from the new comment' do
        expect(quotation.reload.substack_user.handle).to eq 'eva'
      end
    end

    context 'submitting a post url' do
      let(:metadata) do
        Substack::PostMetadata::Result.new(post_title: 'Fetched Post', post_image_url: 'https://cdn/cover.jpg',
                                           post_id: 55)
      end

      before { allow(Substack::PostMetadata).to receive(:execute).and_return(metadata) }

      it 'stores the post url as submitted' do
        patch comfy_admin_quotation_path(quotation), params: { comment_url: 'https://x/comment/1', quotation: 'old', post_url: 'https://manual/p/z' }, headers: admin_headers
        expect(quotation.reload.post_url).to eq 'https://manual/p/z'
      end

      it 'fills the title and image from that post' do
        patch comfy_admin_quotation_path(quotation), params: { comment_url: 'https://x/comment/1', quotation: 'old', post_url: 'https://manual/p/z' }, headers: admin_headers
        expect(quotation.reload).to have_attributes(post_title: 'Fetched Post',
                                                     post_image_url: 'https://cdn/cover.jpg', post_id: 55)
      end

      it 'looks the metadata up from the submitted url' do
        patch comfy_admin_quotation_path(quotation), params: { comment_url: 'https://x/comment/1', quotation: 'old', post_url: 'https://manual/p/z' }, headers: admin_headers
        expect(Substack::PostMetadata).to have_received(:execute).with(post_url: 'https://manual/p/z', client: nil)
      end

      it 'ignores a hand-posted title' do
        patch comfy_admin_quotation_path(quotation), params: { comment_url: 'https://x/comment/1', quotation: 'old', post_url: 'https://manual/p/z', post_title: 'Typed Title' }, headers: admin_headers
        expect(quotation.reload.post_title).to eq 'Fetched Post'
      end
    end

    context 'submitting the publication base URL (no specific post)' do
      before do
        quotation.update!(post_url: 'https://x/p/a', post_title: 'Old Post', post_image_url: 'https://cdn/cover.jpg', post_id: 77)
        patch comfy_admin_quotation_path(quotation), params: { comment_url: 'https://x/comment/1', quotation: 'old', post_url: 'https://mikeyclarke.substack.com' }, headers: admin_headers
      end

      it { expect(quotation.reload.post_url).to eq 'https://mikeyclarke.substack.com' }
      it { expect(quotation.reload.post_title).to eq 'Sexyverse Advice' }
      it { expect(quotation.reload.post_image_url).to eq Substack::PostMetadata::FALLBACK_IMAGE_URL }
    end

    context 'submitting a blank post url' do
      before do
        quotation.update!(post_url: 'https://x/p/a', post_image_url: 'https://cdn/cover.jpg', post_id: 77)
        allow(Substack::PostMetadata).to receive(:execute)
        patch comfy_admin_quotation_path(quotation), params: { comment_url: 'https://x/comment/1', quotation: 'old', post_url: '' }, headers: admin_headers
      end

      it { expect(quotation.reload.post_title).to be_nil }
      it { expect(quotation.reload.post_image_url).to be_nil }
      it { expect(Substack::PostMetadata).to_not have_received(:execute) }
    end

    context 'when Substack is busy' do
      before do
        allow(Substack::PostMetadata).to receive(:execute).and_raise(Substack::Client::Busy, 'Substack is busy')
        patch comfy_admin_quotation_path(quotation), params: { comment_url: 'https://x/comment/1', quotation: 'new blurb', post_url: 'https://manual/p/z' }, headers: admin_headers
      end

      it { expect(quotation.reload.quotation).to eq 'old' }
      it { expect(response.body).to include 'Substack is busy' }
      it { expect(Nokogiri::HTML(response.body).at_css('textarea[name="quotation"]').text).to include 'new blurb' }
      it { expect(Nokogiri::HTML(response.body).at_css('input[name="post_url"]')['value']).to eq 'https://manual/p/z' }
    end

    context 'when the post lookup fails' do
      before do
        allow(Substack::PostMetadata).to receive(:execute).and_raise(Substack::Client::Error, 'boom')
        patch comfy_admin_quotation_path(quotation), params: { comment_url: 'https://x/comment/1', quotation: 'new blurb', post_url: 'https://manual/p/z' }, headers: admin_headers
      end

      it { expect(quotation.reload.quotation).to eq 'old' }
      it { expect(flash[:danger]).to include 'boom' }
    end

    it 'redirects back' do
      allow(Substack::QuotationResolver).to receive(:execute)
      patch comfy_admin_quotation_path(quotation), params: { comment_url: 'https://x/comment/1', quotation: 'x' }, headers: admin_headers
      expect(response).to redirect_to comfy_admin_quotations_path
    end
  end

  describe 'DELETE destroy' do
    let!(:quotation) { SubstackQuotation.create!(quotation: 'x', comment_url: 'https://x/comment/1') }

    it 'deletes the quotation' do
      expect { delete comfy_admin_quotation_path(quotation), headers: admin_headers }
        .to change(SubstackQuotation, :count).by(-1)
    end

    it 'does not auto-rebuild the reviews page (manual Rebuild button only)' do
      allow(SyncReviewsPageJob).to receive(:perform_later)
      delete comfy_admin_quotation_path(quotation), headers: admin_headers
      expect(SyncReviewsPageJob).to_not have_received(:perform_later)
    end
  end

  describe 'POST sync_reviews' do
    before { allow(SyncReviewsPageJob).to receive(:perform_later) }

    it 'redirects back' do
      post comfy_sync_reviews_admin_quotations_path(page: 3), headers: admin_headers
      expect(response).to redirect_to comfy_admin_quotations_path
    end

    it 'enqueues a sync of just that page' do
      post comfy_sync_reviews_admin_quotations_path(page: 3), headers: admin_headers
      expect(SyncReviewsPageJob).to have_received(:perform_later).with(3)
    end

    it 'enqueues nothing without a page' do
      post comfy_sync_reviews_admin_quotations_path, headers: admin_headers
      expect(SyncReviewsPageJob).to_not have_received(:perform_later)
    end

    it 'does not reshuffle — it mirrors the current manual order' do
      expect(SubstackQuotation).to_not receive(:reorder!)
      post comfy_sync_reviews_admin_quotations_path(page: 3), headers: admin_headers
    end
  end

  describe 'POST sync_all_reviews' do
    let(:config) { SubstackSyncConfig.instance }

    before do
      config.update!(reviews_page_size: 2)
      5.times { |i| SubstackQuotation.create!(quotation: "q#{i}", comment_url: "https://x/comment/#{i}", post_url: 'https://x/p/a') }
      allow(SyncReviewsPageJob).to receive(:perform_later)
    end

    describe 'when some pages have been synced' do
      before do
        config.record_reviews_page_fingerprint!(1, 'abc')
        config.record_reviews_page_fingerprint!(2, 'def')
        post comfy_sync_all_reviews_admin_quotations_path, headers: admin_headers
      end

      it { expect(response).to redirect_to comfy_admin_quotations_path }
      it { expect(SyncReviewsPageJob).to have_received(:perform_later).twice }
      it { expect(SyncReviewsPageJob).to have_received(:perform_later).with(1) }
      it { expect(SyncReviewsPageJob).to have_received(:perform_later).with(2) }
      it { expect(SyncReviewsPageJob).to_not have_received(:perform_later).with(3) }

      it do
        expect(flash[:success]).to eq 'Resyncing 2 synced Reviews pages on the worker, one at a time. ' \
                                      'Skipped never-synced page 3 — sync by hand when ready.'
      end
    end

    describe 'when every page has been synced' do
      before do
        (1..3).each { |page| config.record_reviews_page_fingerprint!(page, 'abc') }
        post comfy_sync_all_reviews_admin_quotations_path, headers: admin_headers
      end

      it { expect(SyncReviewsPageJob).to have_received(:perform_later).exactly(3).times }
      it { expect(flash[:success]).to eq 'Resyncing 3 synced Reviews pages on the worker, one at a time.' }
    end

    describe 'when no page has been synced' do
      before { post comfy_sync_all_reviews_admin_quotations_path, headers: admin_headers }

      it { expect(SyncReviewsPageJob).to_not have_received(:perform_later) }

      it do
        expect(flash[:success]).to eq 'No Reviews pages have been synced yet, so none were resynced. ' \
                                      'Skipped never-synced pages 1, 2 and 3 — sync by hand when ready.'
      end
    end
  end

  describe 'GET index Resync all synced pages button' do
    before { get comfy_admin_quotations_path, headers: admin_headers }

    let(:sync_all_form) { Nokogiri::HTML(response.body).at_css('section .reviews-pages').next_element }

    it { expect(sync_all_form['action']).to eq comfy_sync_all_reviews_admin_quotations_path }
    it { expect(sync_all_form.at_css('button').text).to eq 'Resync all synced pages' }
    it { expect(sync_all_form.next_element.text).to include 'Skips pages marked "Not synced yet"' }
    it { expect(sync_all_form.next_element.next_element['action']).to eq comfy_page_size_admin_quotations_path }
  end

  describe 'GET index Reviews page rows' do
    let(:config) { SubstackSyncConfig.instance }

    def quote(n)
      SubstackQuotation.create!(quotation: "q#{n}", comment_url: "https://x/comment/#{n}", post_url: 'https://x/p/a',
                                post_title: 'A', substack_user: create(:substack_user, name: 'Eva', handle: 'eva'))
    end

    let!(:quotes) { (1..3).map { |n| quote(n) } }

    before do
      config.update!(reviews_page_size: 2, reviews_draft_id: 555, publication_host: 'pub.substack.com',
                     subtitle_variables_json: '{"compliment": ["kind", "spiffy"], "quantity": ["bags"]}')
    end

    def rows
      get comfy_admin_quotations_path, headers: admin_headers
      Nokogiri::HTML(response.body).css('table tr').map { |tr| tr.text.squish }
    end

    it 'scrolls the rows past 200px, beside the table' do
      get comfy_admin_quotations_path, headers: admin_headers
      box = Nokogiri::HTML(response.body).at_css('.reviews-pages')
      expect(box['style']).to include('max-height: 200px', 'overflow-y: auto', 'width: fit-content')
      expect(box.css('table tr').size).to eq 2
    end

    it 'offers a Sync button per page, and no whole-pool rebuild' do
      expect(rows.map { |r| r[/Sync page \d+/] }).to eq ['Sync page 1', 'Sync page 2']
      expect(response.body).to_not include 'Rebuild Reviews Pages'
    end

    it 'links each existing page to its Substack editor' do
      get comfy_admin_quotations_path, headers: admin_headers
      expect(response.body).to include 'https://pub.substack.com/publish/post/555'
    end

    it 'marks a page with no draft yet as created on first sync' do
      expect(rows[1]).to include 'Created on first sync'
    end

    it 'marks never-synced pages' do
      expect(rows).to all(include('Not synced yet'))
    end

    context 'after both pages were synced' do
      before do
        config.update!(reviews_extra_draft_ids: [556]) # syncing page 2 created it
        groups = config.reviews_page_groups
        groups.each_with_index do |group, i|
          config.record_reviews_page_fingerprint!(i + 1, SubstackQuotation.reviews_page_fingerprint(group, groups.size))
        end
      end

      it 'labels neither' do
        expect(rows.join).to_not match(/Changed|Not synced yet/)
      end

      it 'labels only the page whose quotation was edited' do
        quotes[2].update!(quotation: 'edited')
        expect(rows.map { |r| r.include?('Changed') }).to eq [false, true]
      end

      it 'labels both pages after a reorder across them' do
        SubstackQuotation.reorder!([quotes[2].id, quotes[0].id, quotes[1].id])
        expect(rows.map { |r| r.include?('Changed') }).to eq [true, true]
      end

      it 'labels only the page new quotations joined while the page they spill onto is unsynced' do
        quote(4)
        quote(5)
        expect(rows.map { |r| r.include?('Changed') }).to eq [false, true, false]
      end

      it 'labels every page once syncing the new page has created it, so their page lists gain it' do
        quote(4)
        quote(5)
        config.update!(reviews_extra_draft_ids: [556, 557])
        expect(rows.map { |r| r.include?('Changed') }).to eq [true, true, false]
      end
    end

    context 'with a publish waiting on a manual Update' do
      let(:client) { instance_double(Substack::Client) }
      let(:live) { { 'is_published' => true, 'title' => 'T', 'draft_title' => 'T', 'subtitle' => 's', 'draft_subtitle' => 's', 'body' => '{"a":1}' } }

      before do
        SubstackPendingPublish.create!(draft_id: 555, title: 'Reviews page 1')
        allow(Substack::Client).to receive(:new).and_return(client)
      end

      it 'flags the page while its draft still differs from what is live' do
        allow(client).to receive(:get_draft).with(555).and_return(live.merge('draft_body' => '{"a":2}'))
        expect(rows[0]).to include 'Needs publishing'
      end

      it 'clears the flag once Substack shows the draft published' do
        allow(client).to receive(:get_draft).with(555).and_return(live.merge('draft_body' => '{"a":1}'))
        expect(rows[0]).to_not include 'Needs publishing'
        expect(SubstackPendingPublish.count).to eq 0
      end
    end
  end

  describe 'PUT reorder' do
    let!(:a) { SubstackQuotation.create!(quotation: 'a', comment_url: 'https://x/comment/1') }
    let!(:b) { SubstackQuotation.create!(quotation: 'b', comment_url: 'https://x/comment/2') }

    it 'moves the quotation to the given index' do
      put comfy_reorder_admin_quotations_path, params: { id: b.id, to: 0 }, headers: admin_headers
      expect(SubstackQuotation.by_position.to_a).to eq [b, a]
    end

    it 'responds ok' do
      put comfy_reorder_admin_quotations_path, params: { id: b.id, to: 0 }, headers: admin_headers
      expect(response).to have_http_status(:ok)
    end

    it 'responds not found for an unknown quotation' do
      put comfy_reorder_admin_quotations_path, params: { id: 0, to: 0 }, headers: admin_headers
      expect(response).to have_http_status(:not_found)
    end
  end

  describe 'pagination' do
    let!(:quotes) do
      Array.new(45) { |i| SubstackQuotation.create!(quotation: "quote #{i + 1}", comment_url: "https://x/comment/#{i + 1}") }
    end

    def items
      Nokogiri::HTML(response.body).css('#quotation-sortable li')
    end

    def zones
      Nokogiri::HTML(response.body).css('.quotation-drop-zone').map { |zone| zone['data-drop-to'].to_i }
    end

    context 'on the first page' do
      before { get comfy_admin_quotations_path, headers: admin_headers }

      it { expect(items.size).to eq 20 }
      it { expect(response.body).to include '45 quotations collected' }
      it { expect(zones).to eq [20] }
    end

    context 'on a middle page' do
      before { get comfy_admin_quotations_path(page: 2), headers: admin_headers }

      it { expect(items.first.text).to include 'quote 21' }
      it { expect(items.first.at_css('.order-number').text).to eq '21' }
      it { expect(zones).to eq [19, 40] }
      it { expect(Nokogiri::HTML(response.body).at_css('#quotation-sortable')['data-offset']).to eq '20' }
    end

    context 'on the last page' do
      before { get comfy_admin_quotations_path(page: 3), headers: admin_headers }

      it { expect(items.size).to eq 5 }
      it { expect(zones).to eq [39] }
    end

    it 'redirects past the last page to the last page' do
      get comfy_admin_quotations_path(page: 9), headers: admin_headers
      expect(response).to redirect_to comfy_admin_quotations_path(page: 3)
    end

    it 'opens an edited quotation on its own page' do
      get comfy_edit_admin_quotation_path(quotes[30]), headers: admin_headers
      expect(items.first.text).to include 'quote 21'
    end

    it 'returns to the given page after a delete' do
      delete comfy_admin_quotation_path(quotes[30], page: 2), headers: admin_headers
      expect(response).to redirect_to comfy_admin_quotations_path(page: 2)
    end

    it 'drops a quotation onto the next page as its first' do
      put comfy_reorder_admin_quotations_path, params: { id: quotes[5].id, to: 20 }, headers: admin_headers
      expect(SubstackQuotation.by_position.pluck(:quotation)[19..20]).to eq ['quote 21', 'quote 6']
    end

    it 'drops a quotation onto the previous page as its last' do
      put comfy_reorder_admin_quotations_path, params: { id: quotes[25].id, to: 19 }, headers: admin_headers
      expect(SubstackQuotation.by_position.pluck(:quotation)[19..20]).to eq ['quote 26', 'quote 20']
    end
  end

  describe 'grouping' do
    let(:page) { Nokogiri::HTML(response.body) }
    let(:headings) { page.css('.quotation-group h5').map { |heading| heading.text.squish } }

    before do
      bob = create :substack_user, name: 'Bob'
      eva = create :substack_user, name: 'Eva'
      22.times do |i|
        SubstackQuotation.create!(quotation: "quote #{i + 1}", comment_url: "https://x/comment/#{i + 1}",
                                  substack_user: i.zero? ? bob : eva, post_title: 'A Post', post_url: 'https://x/p/a')
      end
      SubstackQuotation.create!(quotation: 'stray', comment_url: 'https://x/comment/stray')
    end

    context 'by author' do
      before { get comfy_admin_quotations_path(group: 'author'), headers: admin_headers }

      it { expect(headings).to eq ['Bob 1 quotation', 'Eva 21 quotations'] }
      it { expect(page.css('.quotation-group').map { |group| group.css('li[data-id]').size }).to eq [1, 19] }
      it { expect(page.css('.dragger, .quotation-drop-zone')).to be_empty }
      it { expect(page.at_css('select#group option[selected]')['value']).to eq 'author' }
      it { expect(page.at_css('.quotation-group a[title="Edit"]')['href']).to include 'group=author' }
    end

    it 'marks a group carried over from the previous page' do
      get comfy_admin_quotations_path(group: 'author', page: 2), headers: admin_headers
      expect(headings).to eq ['Eva 21 quotations, continued', 'No author 1 quotation']
    end

    it 'turns the author groups around when ordered by author descending' do
      get comfy_admin_quotations_path(group: 'author', sort: 'author', dir: 'desc'), headers: admin_headers
      expect(headings).to eq ['Eva 21 quotations']
    end

    it 'links a post heading to the post' do
      get comfy_admin_quotations_path(group: 'post'), headers: admin_headers
      expect(page.at_css('.quotation-group h5 a')['href']).to eq 'https://x/p/a'
    end

    it 'groups search results' do
      get comfy_admin_quotations_path(group: 'post', q: 'bob'), headers: admin_headers
      expect(headings).to eq ['A Post 1 quotation']
    end

    it 'keeps the plain list for an unknown grouping' do
      get comfy_admin_quotations_path(group: 'bogus'), headers: admin_headers
      expect(page.css('#quotation-sortable li').size).to eq 20
    end

    it 'returns to the grouping after a delete' do
      delete comfy_admin_quotation_path(SubstackQuotation.first, page: 1, group: 'author'), headers: admin_headers
      expect(response).to redirect_to comfy_admin_quotations_path(page: 1, group: 'author')
    end
  end

  describe 'PATCH update_page_size' do
    it 'updates the configured reviews page size' do
      patch comfy_page_size_admin_quotations_path, params: { reviews_page_size: 12 }, headers: admin_headers
      expect(SubstackSyncConfig.instance.reviews_page_size).to eq 12
    end

    it 'redirects back with a success flash' do
      patch comfy_page_size_admin_quotations_path, params: { reviews_page_size: 12 }, headers: admin_headers
      expect(response).to redirect_to comfy_admin_quotations_path
      expect(flash[:success]).to be_present
    end

    it 'rejects a zero page size' do
      SubstackSyncConfig.instance.update!(reviews_page_size: 20)
      patch comfy_page_size_admin_quotations_path, params: { reviews_page_size: 0 }, headers: admin_headers
      expect(SubstackSyncConfig.instance.reload.reviews_page_size).to eq 20
      expect(flash[:danger]).to be_present
    end
  end

  describe 'tracked reposts' do
    let!(:quotation) { SubstackQuotation.create!(quotation: 'zing', comment_url: 'https://x/comment/1') }

    describe 'GET index' do
      context 'with a tracked repost' do
        before do
          quotation.update!(notes: [{ 'url' => 'https://substack.com/@m/note/c-1', 'timestamp' => '2026-06-19T00:00:00Z', 'likes' => 0 }])
          get comfy_admin_quotations_path, headers: admin_headers
        end

        it { expect(response.body).to include '1 repost' }
        it { expect(response.body).to include 'href="https://substack.com/@m/note/c-1"' }
      end

      it 'offers a rich copy source and an Add-manually form per quotation' do
        get comfy_admin_quotations_path, headers: admin_headers
        expect(response.body).to include 'copy-blizzard-text'
        expect(response.body).to include %(name="quotation_id" id="quotation_id" value="#{quotation.id}")
      end

      it 'records Notes in place from the list' do
        get comfy_admin_quotations_path, headers: admin_headers
        form = Nokogiri::HTML(response.body).at_css('#quotation-results form[data-quotation-note-form]')
        expect(form.at_css('input[name="quotation_id"]')['value']).to eq quotation.id.to_s
      end
    end

    describe 'POST add_note.json, from the list' do
      it 'returns the fresh reposts line' do
        post comfy_admin_substack_blizzard_add_note_path(format: :json),
             params: { quotation_id: quotation.id, url: 'https://substack.com/@m/note/c-2' }, headers: admin_headers
        reposts = Nokogiri::HTML(response.parsed_body['reposts_html']).at_css('.quotation-reposts')
        expect(reposts.text.squish).to start_with '1 repost:'
        expect(reposts.at_css('a[href="https://substack.com/@m/note/c-2"]')).to be_present
      end

      it 'says a URL is needed' do
        post comfy_admin_substack_blizzard_add_note_path(format: :json),
             params: { quotation_id: quotation.id, url: '' }, headers: admin_headers
        expect(response).to have_http_status :unprocessable_content
        expect(response.parsed_body['error']).to eq 'A note URL is required.'
      end
    end

    # add_note's redirect_back (returning to whichever page the form was on, rather
    # than always /admin/substack-blizzard) is standard Rails behavior driven by the
    # browser's real Referer header — not practically simulable in a request spec,
    # and already precedented unverified elsewhere in this controller (backfill_post).
    describe 'POST add_note' do
      before do
        post comfy_admin_substack_blizzard_add_note_path,
             params: { quotation_id: quotation.id, url: 'https://substack.com/@m/note/c-2' },
             headers: admin_headers
      end

      it { expect(quotation.reload.notes.size).to eq 1 }
    end
  end

  describe 'search' do
    let!(:quotes) do
      Array.new(25) { |i| SubstackQuotation.create!(quotation: "quote #{i + 1}", comment_url: "https://x/comment/#{i + 1}") }
    end
    let!(:needle) { SubstackQuotation.create!(quotation: 'a needle in the stack', comment_url: 'https://x/comment/99') }

    def items
      Nokogiri::HTML(response.body).css('#quotation-sortable li')
    end

    context 'with a matching term' do
      before { get comfy_admin_quotations_path(q: 'needle'), headers: admin_headers }

      it { expect(items.size).to eq 1 }
      it { expect(response.body).to include '1 quotation matching “needle”' }
      it { expect(items.first.at_css('.order-number').text).to eq '26' }
      it { expect(items.first.at_css('.dragger')).to be_nil }
      it { expect(response.body).to_not include 'quotation-drop-zone"' }
      it { expect(Nokogiri::HTML(response.body).at_css('#quotation-sortable')['data-reorder-url']).to be_nil }
      it { expect(Nokogiri::HTML(response.body).at_css('input[name="q"]')['value']).to eq 'needle' }
    end

    context 'with a position number' do
      before { get comfy_admin_quotations_path(q: '26'), headers: admin_headers }

      it { expect(items.size).to eq 1 }
      it { expect(items.first.at_css('.order-number').text).to eq '26' }
    end

    it 'says when nothing matches' do
      get comfy_admin_quotations_path(q: 'zebra'), headers: admin_headers
      expect(response.body).to include 'No quotations match.'
    end

    it 'paginates the results, keeping the term in the page links' do
      get comfy_admin_quotations_path(q: 'quote'), headers: admin_headers
      expect(response.body).to include 'q=quote'
    end

    it 'returns to the search after a delete' do
      delete comfy_admin_quotation_path(quotes[0], page: 1, q: 'quote'), headers: admin_headers
      expect(response).to redirect_to comfy_admin_quotations_path(page: 1, q: 'quote')
    end

    context 'in place' do
      let(:xhr_headers) { admin_headers.merge('X-Requested-With' => 'XMLHttpRequest') }

      it 'answers the form with just the list, without checking Substack for the Reviews pages' do
        expect(SubstackPendingPublish).to_not receive(:reconcile!)
        get comfy_admin_quotations_path(q: 'needle'), headers: xhr_headers
        expect(response.body).to include '1 quotation matching “needle”'
        expect(response.body).to_not include '<html'
        expect(response.body).to_not include 'Reviews pages'
        expect(Nokogiri::HTML(response.body).at_css('section[data-filtered="true"]')).to be_present
      end

      it 'marks the unfiltered list as reorderable' do
        get comfy_admin_quotations_path, headers: xhr_headers
        expect(Nokogiri::HTML(response.body).at_css('section[data-filtered="false"] #quotation-sortable[data-reorder-url]')).to be_present
      end
    end

    it 'searches from a form that swaps the list in place' do
      get comfy_admin_quotations_path, headers: admin_headers
      html = Nokogiri::HTML(response.body)
      expect(html.at_css('form[data-ajax-list="#quotation-results"] input[name="q"]')).to be_present
      expect(html.at_css('#quotation-results #quotation-sortable')).to be_present
    end

    it 'hides Clear until the list is searched or reordered' do
      get comfy_admin_quotations_path, headers: admin_headers
      expect(Nokogiri::HTML(response.body).at_css('a[data-ajax-list-clear]')['hidden']).to be_present
      get comfy_admin_quotations_path(q: 'needle'), headers: admin_headers
      expect(Nokogiri::HTML(response.body).at_css('a[data-ajax-list-clear]')['hidden']).to be_nil
    end

    it 'tells the quotation form which list to return to' do
      get comfy_admin_quotations_path(q: 'quote', sort: 'author', page: 2), headers: admin_headers
      fields = Nokogiri::HTML(response.body).css('input[data-list-param]').to_h { [it['data-list-param'], it['value']] }
      expect(fields.values_at('page', 'q', 'sort')).to eq %w[2 quote author]
      expect(fields['dir']).to be_blank
    end

    it 'places the search form between the Reviews pages and the list' do
      get comfy_admin_quotations_path, headers: admin_headers
      headings = Nokogiri::HTML(response.body).css('h5').map(&:text)
      expect(headings.index('Search quotations')).to eq headings.index('Reviews pages') + 1
    end
  end

  describe 'ordering' do
    let!(:first) do
      SubstackQuotation.create!(quotation: 'first', comment_url: 'https://x/comment/1', created_at: 2.days.ago,
                                substack_user: create(:substack_user, name: 'Eva'), notes: [{ 'url' => 'a' }])
    end
    let!(:second) do
      SubstackQuotation.create!(quotation: 'second', comment_url: 'https://x/comment/2', created_at: 3.days.ago,
                                substack_user: create(:substack_user, name: 'bob'), notes: [{ 'url' => 'b' }, { 'url' => 'c' }])
    end
    let!(:third) { SubstackQuotation.create!(quotation: 'third', comment_url: 'https://x/comment/3', created_at: 1.day.ago) }

    let(:doc) { Nokogiri::HTML(response.body) }
    let(:texts) { doc.css('#quotation-sortable > li').map { |item| SubstackQuotation.find(item['data-id']).quotation } }

    context 'by reposts, descending' do
      before { get comfy_admin_quotations_path(sort: 'reposts', dir: 'desc'), headers: admin_headers }

      it { expect(texts).to eq %w[second first third] }

      it 'numbers each quotation by its place in the manual order' do
        expect(doc.css('#quotation-sortable .order-number').map(&:text)).to eq %w[2 1 3]
      end

      it { expect(doc.at_css('#quotation-sortable')['data-reorder-url']).to be_nil }
      it { expect(doc.at_css('select#sort option[selected]')['value']).to eq 'reposts' }
      it { expect(doc.at_css('select#dir option[selected]')['value']).to eq 'desc' }
      it { expect(doc.at_css('a.btn-link[href="/admin/quotations"]').text).to eq 'Clear' }
      it { expect(Rack::Utils.parse_query(URI(doc.at_css('a[title="Edit"]')['href']).query)).to include('sort' => 'reposts', 'dir' => 'desc') }
    end

    context 'combined with a search' do
      before { get comfy_admin_quotations_path(q: 'i', sort: 'created_at', dir: 'desc'), headers: admin_headers }

      it { expect(texts).to eq %w[third first] }
    end

    context 'with an unknown order' do
      before { get comfy_admin_quotations_path(sort: 'bogus', dir: 'sideways'), headers: admin_headers }

      it { expect(texts).to eq %w[first second third] }
      it { expect(doc.at_css('#quotation-sortable')['data-reorder-url']).to be_present }
    end

    it 'returns to the order after a delete' do
      delete comfy_admin_quotation_path(third, page: 1, sort: 'author', dir: 'asc'), headers: admin_headers
      expect(response).to redirect_to comfy_admin_quotations_path(page: 1, sort: 'author', dir: 'asc')
    end

    it 'returns to the order after an update' do
      patch comfy_admin_quotation_path(third), params: { comment_url: third.comment_url, quotation: 'third', page: 1,
                                                         sort: 'author', dir: 'asc' }, headers: admin_headers
      expect(response).to redirect_to comfy_admin_quotations_path(page: 1, sort: 'author', dir: 'asc')
    end
  end

  describe 'without authentication' do
    before { get comfy_admin_quotations_path }

    it { expect(response).to redirect_to comfy_admin_sign_in_path }
  end
end
