# frozen_string_literal: true

require 'rails_helper'

RSpec.describe 'Comfy::Admin::SubstackBlizzardController', type: :request do

  # The Blizzard thank-you wording draws two distinct compliments; configured as in prod.
  before { SubstackSyncConfig.instance.update!(subtitle_variables_json: { compliment: %w[spiffy cracking], quantity: %w[bags] }.to_json) }

  let!(:site) { create :site }
  let!(:layout) { create :layout, site: site }
  let!(:blog_post) { create :post, site: site, layout: layout }
  let!(:category) { create :category, site: site, label: 'Substack' }
  let!(:categorization) { create :categorization, category: category, categorized: blog_post, url: 'https://mikeyclarke.substack.com/p/canonical', data: data }

  let(:data) do
    { 'blizzard' => [
      { 'uid' => 'u0', 'text' => 'stale group text', 'body_json' => { 'type' => 'doc' },
        'notes' => [{ 'url' => 'https://substack.com/profile/4619740-mikey-clarke/note/c-111', 'timestamp' => 90.days.ago.iso8601 }] }
    ] }
  end

  before { reset_cms_config }

  # The local Blizzard rake tasks authenticate with a Bearer token, not a session.
  let(:api_token) { 'test-blizzard-token' }
  let(:api_headers) { { 'Authorization' => "Bearer #{api_token}" } }
  before { allow(BlizzardApiToken).to receive(:value).and_return(api_token) }

  describe 'GET index' do
    before { get comfy_admin_substack_blizzard_path(days: 14), headers: admin_headers }

    it { expect(response).to have_http_status :success }
    it { expect(response.body).to include 'stale group text' }
    it { expect(response.body).to include 'copy-blizzard-text' }
    it { expect(response.body).to include 'search post titles' }
    it { expect(response.body).to include 'href="https://substack.com/profile/4619740-mikey-clarke/note/c-111"' }
    it { expect(Nokogiri::HTML(response.body).at_css('textarea[name="data_json_text"]')['data-cms-cm-fold-top-keys']).to eq 'notes' }

    it 'shows the totals panel' do
      expect(response.body).to include 'Totals'
      expect(response.body).to include 'blizzard entries'
    end

    it 'shows the repost-selection settings form' do
      expect(response.body).to include 'Repost cooldown (hours, posts + quotations):'
    end

    it 'shows the odds-split form prefilled with the configured shares' do
      expect(response.body).to match(/name="quotation_odds_pct"[^>]*value="24"/)
      expect(response.body).to match(/name="unattached_odds_pct"[^>]*value="2"/)
      expect(response.body).to include '>74<'
    end

    it 'explains the 74/24/2 text-vs-quotation-vs-unattached split' do
      expect(response.body).to include 'random featured quotation'
      expect(response.body).to include 'href="/admin/quotations"'
      expect(response.body).to include '74%'
      expect(response.body).to include '24%'
      expect(response.body).to include 'The remaining 2%'
    end

    it 'shows the unattached-notes section with its JSON editor and backfill button' do
      expect(response.body).to include 'Unattached Notes'
      expect(response.body).to include "name='data_json_text'"
      expect(response.body).to include 'Backfill unattached Notes'
    end

    it 'shows the most-likely-to-be-suggested leaderboard' do
      expect(response.body).to include 'Most likely to be suggested next'
    end

    context 'a due group with rich formatting in its stored body_json' do
      let(:data) do
        { 'blizzard' => [
          { 'uid' => 'u0', 'text' => 'a bold quoted group', 'notes' => [],
            'body_json' => { 'type' => 'doc', 'content' => [
              { 'type' => 'paragraph', 'content' => [{ 'type' => 'text', 'text' => 'bold', 'marks' => [{ 'type' => 'bold' }] }] },
              { 'type' => 'blockquote', 'content' => [
                { 'type' => 'paragraph', 'content' => [{ 'type' => 'text', 'text' => 'quoted' }] }
              ] }
            ] } }
        ] }
      end

      it 'renders real HTML marks in the copy source, not just plain text' do
        expect(response.body).to include '<div class=\'blizzard-html\' style=\'display:none;\'><p><strong>bold</strong></p><blockquote><p>quoted</p></blockquote></div>'
      end
    end

    context 'next repost suggestion — nothing due' do
      before do
        allow(Substack::Blizzard::WeightedPicker).to receive(:execute).and_return(nil)
        get comfy_admin_substack_blizzard_path(days: 14), headers: admin_headers
      end

      it { expect(response.body).to include 'Nothing eligible to suggest right now.' }
    end

    context 'next repost suggestion — a text-group pick' do
      before do
        allow(Substack::Blizzard::WeightedPicker).to receive(:execute).and_return(
          { 'categorization_id' => categorization.id, 'uid' => 'u0', 'text' => 'picked text', 'body_json' => { 'type' => 'doc' } }
        )
        get comfy_admin_substack_blizzard_path(days: 14), headers: admin_headers
      end

      it { expect(response.body).to include 'Text group for:' }
      it { expect(response.body).to include 'picked text' }
      it { expect(response.body).to include 'Record &amp; re-seed' }
      it { expect(response.body).to_not include 'Add manually' }
      it { expect(response.body).to include 'Regenerate' }
    end

    context 'next repost suggestion — an unattached-note pick' do
      before do
        allow(Substack::Blizzard::WeightedPicker).to receive(:execute).and_return(
          { 'categorization_id' => nil, 'uid' => 'un1', 'text' => 'unattached pick', 'body_json' => { 'type' => 'doc' } }
        )
        get comfy_admin_substack_blizzard_path(days: 14), headers: admin_headers
      end

      it { expect(response.body).to include 'Unattached note' }
      it { expect(response.body).to include 'Record &amp; re-seed' }
      it { expect(response.body).to_not include 'Add manually' }
    end

    context 'next repost suggestion — a quotation pick' do
      let!(:quotation) { SubstackQuotation.create!(quotation: 'a quote', comment_url: 'https://x/comment/1') }

      before do
        allow(Substack::Blizzard::WeightedPicker).to receive(:execute).and_return(
          { 'categorization_id' => nil, 'uid' => nil, 'quotation_id' => quotation.id, 'text' => 'a quote', 'body_json' => { 'type' => 'doc' } }
        )
        get comfy_admin_substack_blizzard_path(days: 14), headers: admin_headers
      end

      it { expect(response.body).to include 'Quotation' }
      it { expect(response.body).to include 'Add manually' }
      it { expect(response.body).to include %(name="quotation_id" id="quotation_id" value="#{quotation.id}") }
    end

    it 'mounts the background-jobs progress panel' do
      expect(response.body).to include "id='job-progress'"
      expect(response.body).to include 'Background jobs'
    end

    context 'with recorded stat snapshots' do
      let!(:snapshot) { BlizzardStatSnapshot.create!(captured_at: 1.hour.ago, posts: 5, entries: 3, notes: 9) }
      before { get comfy_admin_substack_blizzard_path(days: 14), headers: admin_headers }

      it 'offers a Graph button opening the chart modal' do
        expect(response.body).to include "data-target='#blizzard-graph-modal'"
        expect(response.body).to include "id='blizzard-graph-modal'"
        expect(response.body).to include "id='blizzard-stats-chart'"
      end
    end

    context 'chart labels are in Wellington time, not UTC' do
      let!(:snapshot) { BlizzardStatSnapshot.create!(captured_at: Time.utc(2026, 7, 9, 2, 48), posts: 1, entries: 1, notes: 1) }
      before { get comfy_admin_substack_blizzard_path(days: 14), headers: admin_headers }

      it { expect(response.body).to include '9 Jul 14:48' }  # 02:48 UTC + 12
      it { expect(response.body).to_not include '9 Jul 02:48' }
    end

    context 'days=0 is accepted' do
      before { get comfy_admin_substack_blizzard_path(days: 0), headers: admin_headers }
      it { expect(response).to have_http_status :success }
      it { expect(response.body).to include 'stale group text' }
    end

    context 'q filters by post title' do
      let!(:blog_post) { create :post, site: site, layout: layout, title: 'Findable Post' }

      context 'matching title' do
        before { get comfy_admin_substack_blizzard_path(days: 14, q: 'findable'), headers: admin_headers }
        it { expect(response.body).to include 'stale group text' }
      end

      context 'non-matching title' do
        before { get comfy_admin_substack_blizzard_path(days: 14, q: 'nope'), headers: admin_headers }
        # The group is filtered out of the due list; it still appears in the
        # (filter-independent) forecast payload, so assert on the due list itself.
        it { expect(response.body).to include 'No text groups have' }
      end
    end

    context 'a post with multiple stale groups lists its title only once' do
      let!(:blog_post) { create :post, site: site, layout: layout, title: 'Just Once Post' }
      let(:data) do
        { 'blizzard' => [
          { 'text' => 'group one', 'body_json' => {}, 'notes' => [{ 'url' => 'u1', 'timestamp' => 90.days.ago.iso8601 }] },
          { 'text' => 'group two', 'body_json' => {}, 'notes' => [{ 'url' => 'u2', 'timestamp' => 80.days.ago.iso8601 }] }
        ] }
      end

      # Rendered link text appears once in the due list; the title also appears
      # in the forecast payload (one per group), so scope the count to the link.
      it { expect(response.body.scan('>Just Once Post<').size).to eq 1 }
      it { expect(response.body).to include 'group one' }
      it { expect(response.body).to include 'group two' }
    end

    context 'pagination at 20 per page' do
      let(:data) do
        { 'blizzard' => (0..20).map { |n| { 'text' => "blizz group #{n}", 'body_json' => {}, 'notes' => [{ 'url' => "u#{n}", 'timestamp' => (100 - n).days.ago.iso8601 }] } } }
      end

      context 'page 1' do
        before { get comfy_admin_substack_blizzard_path(days: 14, page: 1), headers: admin_headers }
        it { expect(response.body).to include 'blizz group 0<' }
        it { expect(response.body).to_not include 'blizz group 20<' }
      end

      context 'page 2' do
        before { get comfy_admin_substack_blizzard_path(days: 14, page: 2), headers: admin_headers }
        it { expect(response.body).to include 'blizz group 20<' }
      end
    end

    context 'days is clamped to 1..60' do
      before { get comfy_admin_substack_blizzard_path(days: 999), headers: admin_headers }
      it { expect(response.body).to include 'older than (days)' }
    end
  end

  describe 'GET index, filtering in place' do
    let(:xhr_headers) { admin_headers.merge('X-Requested-With' => 'XMLHttpRequest') }

    it 'filters from a form that swaps the due list in place' do
      get comfy_admin_substack_blizzard_path(days: 14), headers: admin_headers
      html = Nokogiri::HTML(response.body)
      expect(html.at_css('form[data-ajax-list="#blizzard-due"] input[name="q"]')).to be_present
      expect(html.at_css('#blizzard-due').text).to include 'stale group text'
    end

    it 'answers the form with just the due list, without drawing a suggestion' do
      expect(Substack::Blizzard::WeightedPicker).to_not receive(:execute)
      get comfy_admin_substack_blizzard_path(days: 14, q: blog_post.title), headers: xhr_headers
      expect(response.body).to include 'stale group text'
      expect(response.body).to_not include '<html'
      expect(response.body).to_not include 'Repost selection'
    end

    it 'keeps the filter in the list it returns' do
      get comfy_admin_substack_blizzard_path(days: 14, q: 'no such title'), headers: xhr_headers
      expect(response.body).to include 'No text groups have a most-recent note older than 14 days.'
    end

    it 'carries the filter into each record form' do
      get comfy_admin_substack_blizzard_path(days: 9, q: blog_post.title), headers: xhr_headers
      form = Nokogiri::HTML(response.body).at_css('form[action$="record-and-reseed"]')
      expect(form.at_css('input[name="days"]')['value']).to eq '9'
      expect(form.at_css('input[name="q"]')['value']).to eq blog_post.title
    end
  end

  describe 'weighted repost API (local task)' do
    let(:new_url) { 'https://substack.com/profile/4619740-mikey-clarke/note/c-333' }

    describe 'POST repost/tick.json' do
      before { post comfy_admin_substack_blizzard_repost_tick_path(format: :json), headers: api_headers }

      it { expect(response).to have_http_status :success }
      it { expect(response.parsed_body['uid']).to eq 'u0' }
      it { expect(response.parsed_body['body_json']).to eq({ 'type' => 'doc' }) }
      it { expect(response.parsed_body['post_url']).to eq categorization.url }
      it 'claims by stamping last_reposted_at' do
        expect(BlizzardScheduleConfig.instance.last_reposted_at).to be_present
      end
    end

    describe 'GET repost/preview.json (dry run, no claiming)' do
      before { get comfy_admin_substack_blizzard_repost_preview_path(format: :json), headers: api_headers }

      it { expect(response.parsed_body['uid']).to eq 'u0' }
      it { expect(BlizzardScheduleConfig.instance.last_reposted_at).to be_nil }
    end

    describe 'POST repost/confirm.json' do
      before do
        post comfy_admin_substack_blizzard_repost_confirm_path(format: :json),
             params: { categorization_id: categorization.id, uid: 'u0', url: new_url, timestamp: '2026-07-04T00:00:00Z' },
             headers: api_headers
      end

      it { expect(response.parsed_body['ok']).to be true }
      it { expect(categorization.reload.data['blizzard'][0]['notes'].map { |n| n['url'] }).to include new_url }

      it 'is idempotent — a repeat confirm does not double-append' do
        post comfy_admin_substack_blizzard_repost_confirm_path(format: :json),
             params: { categorization_id: categorization.id, uid: 'u0', url: new_url, timestamp: '2026-07-04T00:00:00Z' },
             headers: api_headers
        expect(categorization.reload.data['blizzard'][0]['notes'].count { |n| n['url'] == new_url }).to eq 1
      end
    end

    describe 'token auth' do
      it 'rejects a wrong token' do
        post comfy_admin_substack_blizzard_repost_tick_path(format: :json), headers: { 'Authorization' => 'Bearer nope' }
        expect(response).to have_http_status :unauthorized
        expect(BlizzardScheduleConfig.instance.last_reposted_at).to be_nil
      end

      it 'rejects a missing token' do
        get comfy_admin_substack_blizzard_repost_preview_path(format: :json)
        expect(response).to have_http_status :unauthorized
      end

      it 'rejects every token when none is configured' do
        allow(BlizzardApiToken).to receive(:value).and_return('')
        get comfy_admin_substack_blizzard_repost_preview_path(format: :json), headers: { 'Authorization' => 'Bearer ' }
        expect(response).to have_http_status :unauthorized
      end

      it 'does not open the rest of the admin' do
        get comfy_admin_substack_blizzard_path, headers: api_headers
        expect(response).to redirect_to comfy_admin_sign_in_path
      end
    end
  end

  describe 'GET quotation/preview.json (local preview task)' do
    let!(:quotation) do
      SubstackQuotation.create!(quotation: 'a memorable blurb', comment_url: 'https://x/comment/1',
                                post_title: 'Ch 1', post_url: 'https://mikeyclarke.substack.com/p/ch-1',
                                substack_user: create(:substack_user, name: 'Eva', handle: 'eva'))
    end

    describe 'a random quotation' do
      before { get comfy_admin_substack_blizzard_quotation_preview_path(format: :json), headers: api_headers }

      it { expect(response).to have_http_status :success }
      it { expect(response.parsed_body['text']).to eq 'a memorable blurb' }
      it { expect(response.parsed_body['post_url']).to eq 'https://mikeyclarke.substack.com/p/ch-1' }
      it { expect(response.parsed_body['body_json']['type']).to eq 'doc' }
    end

    describe 'a random quotation when the only one is unshared' do
      before do
        quotation.update!(share: false)
        get comfy_admin_substack_blizzard_quotation_preview_path(format: :json), headers: api_headers
      end

      it { expect(response.parsed_body).to eq({}) }
    end

    describe 'an unshared quotation asked for by id' do
      before do
        quotation.update!(share: false)
        get comfy_admin_substack_blizzard_quotation_preview_path(id: quotation.id, format: :json), headers: api_headers
      end

      it { expect(response.parsed_body['text']).to eq 'a memorable blurb' }
    end

    describe 'a specific quotation by id' do
      let!(:other) { SubstackQuotation.create!(quotation: 'a different blurb', comment_url: 'https://x/comment/2') }
      before { get comfy_admin_substack_blizzard_quotation_preview_path(id: other.id, format: :json), headers: api_headers }

      it { expect(response.parsed_body['text']).to eq 'a different blurb' }
    end

    describe 'no quotations exist' do
      before do
        SubstackQuotation.delete_all
        get comfy_admin_substack_blizzard_quotation_preview_path(format: :json), headers: api_headers
      end

      it { expect(response.parsed_body).to eq({}) }
    end
  end

  describe 'POST settings' do
    before do
      post comfy_admin_substack_blizzard_settings_path,
           params: { cooldown_hours: 8 }, headers: admin_headers
    end

    it { expect(response).to redirect_to comfy_admin_substack_blizzard_path(days: 14) }
    it { expect(BlizzardScheduleConfig.instance.cooldown_hours).to eq 8 }

    context 'invalid cooldown is rejected' do
      before do
        post comfy_admin_substack_blizzard_settings_path,
             params: { cooldown_hours: -1 }, headers: admin_headers
      end
      it { expect(flash[:danger]).to be_present }
    end
  end

  describe 'POST odds' do
    before do
      post comfy_admin_substack_blizzard_odds_path,
           params: { quotation_odds_pct: 30, unattached_odds_pct: 5 }, headers: admin_headers
    end

    it { expect(response).to redirect_to comfy_admin_substack_blizzard_path(days: 14) }
    it { expect(BlizzardScheduleConfig.instance.quotation_odds_pct).to eq 30 }
    it { expect(BlizzardScheduleConfig.instance.unattached_odds_pct).to eq 5 }

    context 'odds summing over 100 are rejected' do
      before do
        post comfy_admin_substack_blizzard_odds_path,
             params: { quotation_odds_pct: 60, unattached_odds_pct: 50 }, headers: admin_headers
      end
      it { expect(flash[:danger]).to be_present }
      it { expect(BlizzardScheduleConfig.instance.quotation_odds_pct).to eq 30 }
    end
  end

  describe 'POST add_note.json (local repost task API)' do
    before do
      post comfy_admin_substack_blizzard_add_note_path(format: :json),
           params: { categorization_id: categorization.id, uid: 'u0',
                     url: 'https://substack.com/profile/4619740-mikey-clarke/note/c-222', timestamp: '2026-06-22T00:00:00Z' },
           headers: admin_headers
    end

    it { expect(response).to have_http_status :success }
    it { expect(JSON.parse(response.body)['success']).to be true }
    it { expect(categorization.reload.data['blizzard'][0]['notes'].size).to eq 2 }
    it { expect(Nokogiri::HTML(response.parsed_body['history_html']).at_css('.blizzard-history').text).to include 'Posted as a Note 2 times:' }

    context 'invalid (missing url) returns 422' do
      before do
        post comfy_admin_substack_blizzard_add_note_path(format: :json),
             params: { categorization_id: categorization.id, uid: 'u0', url: '', timestamp: '2026-06-22T00:00:00Z' },
             headers: admin_headers
      end
      it { expect(response).to have_http_status :unprocessable_entity }
      it { expect(JSON.parse(response.body)['success']).to be false }
    end
  end

  describe 'POST record_and_reseed' do
    let(:rich_body) { { 'type' => 'doc', 'content' => [{ 'type' => 'paragraph', 'content' => [{ 'type' => 'text', 'text' => 'reseeded' }] }] } }
    let(:note_url) { 'https://substack.com/@mikeyclarke/note/c-999' }

    before do
      SubstackSyncConfig.instance.update!(session_cookie: 'sess')
      stub_request(:get, 'https://substack.com/api/v1/reader/comment/999')
        .to_return(status: 200, body: { 'comment' => { 'body_json' => rich_body, 'date' => '2026-10-01T07:00:00Z' } }.to_json)
      post comfy_admin_substack_blizzard_record_and_reseed_path,
           params: { categorization_id: categorization.id, uid: 'u0', url: note_url, days: 14, page: 2 },
           headers: admin_headers
    end

    it { expect(response).to redirect_to comfy_admin_substack_blizzard_path(days: 14, page: 2) }
    it { expect(WebMock).to have_requested(:get, 'https://substack.com/api/v1/reader/comment/999').once }
    it { expect(flash[:success]).to be_present }
    it { expect(categorization.reload.data['blizzard'][0]['text']).to start_with 'reseeded' }
    it { expect(categorization.reload.data['blizzard'][0]['notes'].size).to eq 2 }
    it { expect(categorization.reload.data['blizzard'][0]['notes'].last).to include('url' => note_url, 'timestamp' => '2026-10-01T07:00:00Z') }
    it { expect(BlizzardScheduleConfig.instance.last_reposted_at).to be_present }

    context 'a url that is not a Note URL' do
      let(:note_url) { 'https://example.com/not-a-note' }

      it { expect(flash[:danger]).to include 'Not a Substack note URL' }
      it { expect(categorization.reload.data['blizzard'][0]['notes'].size).to eq 1 }
      it { expect(categorization.reload.data['blizzard'][0]['text']).to eq 'stale group text' }
      it { expect(BlizzardScheduleConfig.instance.last_reposted_at).to be_nil }
    end

    context 'a blank url' do
      let(:note_url) { '' }

      it { expect(flash[:danger]).to be_present }
      it { expect(categorization.reload.data['blizzard'][0]['notes'].size).to eq 1 }
    end

    context 'the re-seed fails after the url validates' do
      let(:rich_body) { {} }

      it { expect(flash[:warning]).to include 'could not re-seed' }
      it { expect(categorization.reload.data['blizzard'][0]['notes'].size).to eq 2 }
      it { expect(categorization.reload.data['blizzard'][0]['text']).to eq 'stale group text' }
    end

    context 'an unattached entry (no categorization_id)' do
      before do
        BlizzardScheduleConfig.instance.update!(
          data: { 'blizzard' => [{ 'uid' => 'un1', 'text' => 'unattached text', 'body_json' => {}, 'notes' => [] }] }
        )
        post comfy_admin_substack_blizzard_record_and_reseed_path,
             params: { categorization_id: '', uid: 'un1', url: note_url, days: 14 },
             headers: admin_headers
      end

      it { expect(flash[:success]).to be_present }
      it { expect(BlizzardScheduleConfig.instance.data['blizzard'][0]['text']).to start_with 'reseeded' }
      it { expect(BlizzardScheduleConfig.instance.data['blizzard'][0]['notes'].size).to eq 1 }
    end
  end

  describe 'recording a Note when Substack is busy' do
    let(:note_url) { 'https://substack.com/@mikeyclarke/note/c-999' }
    let(:record_params) { { categorization_id: categorization.id, uid: 'u0', url: note_url } }

    before do
      SubstackSyncConfig.instance.update!(session_cookie: 'sess')
      stub_request(:get, 'https://substack.com/api/v1/reader/comment/999').to_return(status: 429)
    end

    context 'with record_and_reseed' do
      before { post comfy_admin_substack_blizzard_record_and_reseed_path(format: :json), params: record_params, headers: admin_headers }

      it { expect(response.parsed_body['error']).to include 'Substack is busy' }
      it { expect(categorization.reload.data['blizzard'][0]['notes'].size).to eq 1 }
    end

    context 'with add_note' do
      before { post comfy_admin_substack_blizzard_add_note_path(format: :json), params: record_params, headers: admin_headers }

      it { expect(response).to have_http_status :unprocessable_entity }
      it { expect(response.parsed_body['error']).to include 'Substack is busy' }
      it { expect(categorization.reload.data['blizzard'][0]['notes'].size).to eq 1 }
    end

    context 'with add_note from a plain form' do
      before { post comfy_admin_substack_blizzard_add_note_path, params: record_params, headers: admin_headers }

      it { expect(flash[:danger]).to include 'Substack is busy' }
    end
  end

  describe 'POST record_and_reseed, json format (async from the Next repost suggestion widget)' do
    let(:rich_body) { { 'type' => 'doc', 'content' => [{ 'type' => 'paragraph', 'content' => [{ 'type' => 'text', 'text' => 'reseeded' }] }] } }
    let(:note_url) { 'https://substack.com/@mikeyclarke/note/c-999' }

    before do
      SubstackSyncConfig.instance.update!(session_cookie: 'sess')
      stub_request(:get, 'https://substack.com/api/v1/reader/comment/999')
        .to_return(status: 200, body: { 'comment' => { 'body_json' => rich_body } }.to_json)
      post comfy_admin_substack_blizzard_record_and_reseed_path(format: :json),
           params: { categorization_id: categorization.id, uid: 'u0', url: note_url },
           headers: admin_headers
    end

    it { expect(response).to have_http_status :success }
    it { expect(response.parsed_body['success']).to be true }
    it { expect(response.parsed_body['text']).to start_with 'reseeded' }
    it { expect(response.parsed_body['html']).to include '<p>reseeded</p>' }
    it { expect(response.parsed_body['history_html']).to include 'Posted as a Note 2 times:' }

    context 'a url that is not a Note URL' do
      let(:note_url) { 'https://example.com/not-a-note' }

      it { expect(response).to have_http_status :unprocessable_entity }
      it { expect(response.parsed_body['error']).to eq 'Not a Substack note URL' }
    end

    context 'the re-seed fails after the url validates' do
      let(:rich_body) { {} }

      it { expect(response).to have_http_status :success }
      it { expect(response.parsed_body['warning']).to be_present }
      it { expect(response.parsed_body).to_not have_key 'html' }
    end
  end

  describe 'GET next_repost_suggestion (Regenerate)' do
    it 'renders a fresh fragment with no page chrome' do
      allow(Substack::Blizzard::WeightedPicker).to receive(:execute).and_return(
        { 'categorization_id' => categorization.id, 'uid' => 'u0', 'text' => 'regenerated pick', 'body_json' => { 'type' => 'doc' } }
      )
      get comfy_admin_substack_blizzard_next_repost_suggestion_path, headers: admin_headers

      expect(response.body).to include 'regenerated pick'
      expect(response.body).to include 'Regenerate'
      expect(response.body).to_not include '<html'
    end

    it 'offers a Regenerate button per repost type' do
      allow(Substack::Blizzard::WeightedPicker).to receive(:execute).and_return(
        { 'categorization_id' => categorization.id, 'uid' => 'u0', 'text' => 'regenerated pick', 'body_json' => { 'type' => 'doc' } }
      )
      get comfy_admin_substack_blizzard_next_repost_suggestion_path(days: 14), headers: admin_headers
      html = Nokogiri::HTML(response.body)

      expect(html.css('.regenerate-suggestion').map { it.text.strip }).to eq ['Regenerate', 'Text group', 'Quotation', 'Unattached']
      expect(html.css('.regenerate-suggestion').map { it['data-url'] }.last).to include 'kind=unattached'
      expect(html.at_css('.buttons')['style']).to include 'width: 150px'
    end

    it 'shows a text group\'s title on one line, and its Note history' do
      allow(Substack::Blizzard::WeightedPicker).to receive(:execute).and_return(
        { 'categorization_id' => categorization.id, 'uid' => 'u0', 'text' => 'regenerated pick', 'body_json' => { 'type' => 'doc' } }
      )
      get comfy_admin_substack_blizzard_next_repost_suggestion_path, headers: admin_headers
      html = Nokogiri::HTML(response.body)

      expect(html.at_css('p[title]')['style']).to include 'text-overflow: ellipsis'
      expect(html.at_css('.blizzard-history').text).to include 'Posted as a Note 1 time:'
      expect(html.at_css('.blizzard-history a')['href']).to eq 'https://substack.com/profile/4619740-mikey-clarke/note/c-111'
    end

    it 'draws only from the asked-for pool' do
      allow(Substack::Blizzard::WeightedPicker).to receive(:execute).and_return(nil)
      get comfy_admin_substack_blizzard_next_repost_suggestion_path(kind: 'quotation'), headers: admin_headers

      expect(Substack::Blizzard::WeightedPicker).to have_received(:execute).with(dry_run: true, kind: 'quotation')
      expect(response.body).to include 'No quotation is eligible right now.'
      expect(response.body).to include 'regenerate-suggestion'
    end

    it 'ignores an unknown kind' do
      allow(Substack::Blizzard::WeightedPicker).to receive(:execute).and_return(nil)
      get comfy_admin_substack_blizzard_next_repost_suggestion_path(kind: 'bogus'), headers: admin_headers

      expect(Substack::Blizzard::WeightedPicker).to have_received(:execute).with(dry_run: true, kind: nil)
    end

    it 'says when an unattached note has never been posted' do
      BlizzardScheduleConfig.instance.update!(data: { 'blizzard' => [{ 'uid' => 'un1', 'text' => 't', 'body_json' => {}, 'notes' => [] }] })
      allow(Substack::Blizzard::WeightedPicker).to receive(:execute).and_return(
        { 'categorization_id' => nil, 'uid' => 'un1', 'text' => 'loose pick', 'body_json' => { 'type' => 'doc' } }
      )
      get comfy_admin_substack_blizzard_next_repost_suggestion_path, headers: admin_headers

      expect(response.body).to include 'Not posted as a Note yet.'
    end

    it 'shows the nothing-eligible message when there is no pick' do
      allow(Substack::Blizzard::WeightedPicker).to receive(:execute).and_return(nil)
      get comfy_admin_substack_blizzard_next_repost_suggestion_path, headers: admin_headers

      expect(response.body).to include 'Nothing eligible to suggest right now.'
    end

    context 'when the pick is a quotation' do
      let(:eva) { create :substack_user, name: 'Eva', handle: 'eva', pronouns: 'she/her' }
      let(:quotation) { SubstackQuotation.create!(quotation: 'q', comment_url: 'https://x/comment/1', substack_user: eva) }

      before do
        allow(Substack::Blizzard::WeightedPicker).to receive(:execute).and_return(
          { 'quotation_id' => quotation.id, 'text' => 'quoted pick', 'body_json' => { 'type' => 'doc' } }
        )
        get comfy_admin_substack_blizzard_next_repost_suggestion_path, headers: admin_headers
      end

      it { expect(response.body).to include %(href="#{comfy_edit_admin_quotation_path(quotation)}">Quotation</a>) }
      it { expect(response.body).to include 'by Eva' }
      it { expect(response.body).to include '(she/her)' }
      it { expect(response.body).to include %(href="#{edit_comfy_admin_substack_user_path(eva)}">Comfy</a>) }
      it { expect(response.body).to include %(href="https://substack.com/@eva">Substack</a>) }
      it { expect(response.body).to include 'Not posted as a Note yet.' }
    end
  end

  describe 'POST add_note (manual paste-back)' do
    include ActiveSupport::Testing::TimeHelpers

    context 'with a url' do
      before do
        post comfy_admin_substack_blizzard_add_note_path,
             params: { categorization_id: categorization.id, uid: 'u0',
                       url: 'https://substack.com/profile/4619740-mikey-clarke/note/c-222', days: 14 },
             headers: admin_headers
      end

      it { expect(response).to redirect_to comfy_admin_substack_blizzard_path(days: 14) }
      it { expect(categorization.reload.data['blizzard'][0]['notes'].size).to eq 2 }
      it 'resets the suggestion pacing clock' do
        expect(BlizzardScheduleConfig.instance.last_reposted_at).to be_present
      end
    end

    context 'a missing url does not reset the suggestion pacing clock' do
      before do
        post comfy_admin_substack_blizzard_add_note_path,
             params: { categorization_id: categorization.id, uid: 'u0', url: '', days: 14 },
             headers: admin_headers
      end

      it { expect(BlizzardScheduleConfig.instance.last_reposted_at).to be_nil }
    end

    context 'retains the page number on redirect' do
      before do
        post comfy_admin_substack_blizzard_add_note_path,
             params: { categorization_id: categorization.id, uid: 'u0',
                       url: 'https://substack.com/profile/4619740-mikey-clarke/note/c-222', days: 14, page: 3 },
             headers: admin_headers
      end

      it { expect(response).to redirect_to comfy_admin_substack_blizzard_path(days: 14, page: 3) }
    end

    context 'resolves the real creation timestamp from Substack when available' do
      before do
        SubstackSyncConfig.instance.update!(session_cookie: 'sess')
        stub_request(:get, 'https://substack.com/api/v1/reader/comment/222')
          .to_return(status: 200, body: { 'comment' => { 'date' => '2025-06-21T07:00:00Z' } }.to_json)
        post comfy_admin_substack_blizzard_add_note_path,
             params: { categorization_id: categorization.id, uid: 'u0',
                       url: 'https://substack.com/profile/4619740-mikey-clarke/note/c-222', days: 14 },
             headers: admin_headers
      end

      it { expect(categorization.reload.data['blizzard'][0]['notes'].last['timestamp']).to eq '2025-06-21T07:00:00Z' }
    end

    context 'falls back to the current time when the Substack lookup fails' do
      around { |example| travel_to(Time.utc(2026, 7, 4, 12, 0, 0)) { example.run } }

      before do
        SubstackSyncConfig.instance.update!(session_cookie: 'sess')
        stub_request(:get, 'https://substack.com/api/v1/reader/comment/222').to_return(status: 500, body: 'boom')
        post comfy_admin_substack_blizzard_add_note_path,
             params: { categorization_id: categorization.id, uid: 'u0',
                       url: 'https://substack.com/profile/4619740-mikey-clarke/note/c-222', days: 14 },
             headers: admin_headers
      end

      it { expect(categorization.reload.data['blizzard'][0]['notes'].last['timestamp']).to eq '2026-07-04T12:00:00Z' }
    end

    context 'falls back to the current time when the url has no recognizable comment id' do
      around { |example| travel_to(Time.utc(2026, 7, 4, 12, 0, 0)) { example.run } }

      before do
        post comfy_admin_substack_blizzard_add_note_path,
             params: { categorization_id: categorization.id, uid: 'u0', url: 'https://example.com/not-a-note', days: 14 },
             headers: admin_headers
      end

      it { expect(categorization.reload.data['blizzard'][0]['notes'].last['timestamp']).to eq '2026-07-04T12:00:00Z' }
    end

    context 'missing url' do
      before do
        post comfy_admin_substack_blizzard_add_note_path,
             params: { categorization_id: categorization.id, uid: 'u0', url: '', days: 14 },
             headers: admin_headers
      end
      it { expect(categorization.reload.data['blizzard'][0]['notes'].size).to eq 1 }
      it { expect(flash[:danger]).to be_present }
    end

    context 'an unattached entry (no categorization_id)' do
      before do
        BlizzardScheduleConfig.instance.update!(
          data: { 'blizzard' => [{ 'uid' => 'un1', 'text' => 'unattached text', 'notes' => [] }] }
        )
        post comfy_admin_substack_blizzard_add_note_path,
             params: { categorization_id: '', uid: 'un1',
                       url: 'https://substack.com/profile/4619740-mikey-clarke/note/c-333', days: 14 },
             headers: admin_headers
      end

      it { expect(response).to redirect_to comfy_admin_substack_blizzard_path(days: 14) }
      it { expect(flash[:success]).to be_present }
      it { expect(BlizzardScheduleConfig.instance.data['blizzard'][0]['notes'].size).to eq 1 }
      it { expect(BlizzardScheduleConfig.instance.data['blizzard'][0]['notes'].first['likes']).to eq 0 }
    end

    context 'a quotation (quotation_id, no categorization_id/uid)' do
      let!(:quotation) { SubstackQuotation.create!(quotation: 'zing', comment_url: 'https://x/comment/1') }

      before do
        post comfy_admin_substack_blizzard_add_note_path,
             params: { quotation_id: quotation.id,
                       url: 'https://substack.com/profile/4619740-mikey-clarke/note/c-444' },
             headers: admin_headers
      end

      it { expect(flash[:success]).to be_present }
      it { expect(quotation.reload.notes.size).to eq 1 }
      it { expect(quotation.reload.notes.first).to include('url' => 'https://substack.com/profile/4619740-mikey-clarke/note/c-444', 'likes' => 0) }
    end
  end

  describe 'GET job_progress.json' do
    before do
      JobProgress.begin!('backfill_all', label: 'Backfill all posts’ notes', total: 10).update!(completed: 4)
      JobProgress.begin!('refresh_note_post_likes', label: 'Refresh', total: 5).finish!
      get comfy_admin_substack_blizzard_job_progress_path(format: :json), headers: admin_headers
    end

    it { expect(response).to have_http_status :success }
    it { expect(response.parsed_body.size).to eq 1 }
    it { expect(response.parsed_body.first['key']).to eq 'backfill_all' }
    it { expect(response.parsed_body.first['completed']).to eq 4 }
    it { expect(response.parsed_body.first['percent']).to eq 40 }
    it { expect(response.parsed_body.first['status']).to eq 'running' }
    it 'omits finished jobs so their bar disappears' do
      expect(response.parsed_body.map { |r| r['key'] }).to_not include('refresh_note_post_likes')
    end
  end

  describe 'POST backfill_all' do
    before do
      allow(BackfillAllJob).to receive(:perform_later)
      post comfy_admin_substack_blizzard_backfill_all_path, headers: admin_headers
    end

    it { expect(BackfillAllJob).to have_received(:perform_later) }
    it { expect(response).to redirect_to comfy_admin_substack_blizzard_path(days: 14) }
    it { expect(flash[:success]).to be_present }
  end

  describe 'POST refresh_likes' do
    before do
      allow(RefreshNotePostLikesJob).to receive(:perform_later)
      post comfy_admin_substack_blizzard_refresh_likes_path, headers: admin_headers
    end

    it { expect(RefreshNotePostLikesJob).to have_received(:perform_later) }
    it { expect(response).to redirect_to comfy_admin_substack_blizzard_path(days: 14) }
    it { expect(flash[:success]).to be_present }
  end

  describe 'POST backfill_post' do
    context 'for a post with a Substack categorization' do
      before do
        allow(BackfillPostJob).to receive(:perform_later)
        post comfy_admin_substack_blizzard_backfill_post_path, params: { post_id: blog_post.id }, headers: admin_headers
      end

      it { expect(BackfillPostJob).to have_received(:perform_later).with(categorization.id) }
      it { expect(flash[:success]).to be_present }
    end

    context 'for a post with no Substack categorization' do
      let!(:bare_post) { create :post, site: site, layout: layout, title: 'No notes here' }
      before do
        allow(BackfillPostJob).to receive(:perform_later)
        post comfy_admin_substack_blizzard_backfill_post_path, params: { post_id: bare_post.id }, headers: admin_headers
      end

      it { expect(BackfillPostJob).to_not have_received(:perform_later) }
      it { expect(flash[:danger]).to be_present }
    end
  end

  describe 'POST backfill_unattached' do
    before do
      allow(BackfillUnattachedNotesJob).to receive(:perform_later)
      post comfy_admin_substack_blizzard_backfill_unattached_path, headers: admin_headers
    end

    it { expect(BackfillUnattachedNotesJob).to have_received(:perform_later) }
    it { expect(response).to redirect_to comfy_admin_substack_blizzard_path(days: 14) }
    it { expect(flash[:success]).to be_present }
  end

  describe 'POST notes-json (update_notes_json)' do
    context 'valid JSON' do
      before do
        post comfy_admin_substack_blizzard_notes_json_path,
             params: { data_json_text: '{"notes":["https://x/note/c-1"]}' }, headers: admin_headers
      end

      it { expect(BlizzardScheduleConfig.instance.data).to eq('notes' => ['https://x/note/c-1']) }
      it { expect(response).to redirect_to comfy_admin_substack_blizzard_path(days: 14) }
      it { expect(flash[:success]).to be_present }
    end

    context 'invalid JSON' do
      before { post comfy_admin_substack_blizzard_notes_json_path, params: { data_json_text: 'not json' }, headers: admin_headers }

      it { expect(flash[:danger]).to be_present }
    end
  end
  describe 'scheduling Notes' do
    include ActiveSupport::Testing::TimeHelpers

    around { |example| travel_to(Time.zone.parse('2026-12-19 10:30')) { example.run } }

    let(:note_url) { 'https://substack.com/profile/4619740-mikey-clarke/note/c-777' }

    before do
      SubstackSyncConfig.instance.update!(session_cookie: 'sess')
      stub_request(:get, %r{https://substack.com/api/v1/feed/drafts}).to_return(status: 200, body: { 'drafts' => [], 'hasMore' => false }.to_json)
      stub_request(:post, 'https://substack.com/api/v1/comment/attachment').to_return(status: 200, body: { 'id' => 'att-1' }.to_json)
      stub_request(:post, 'https://substack.com/api/v1/comment/draft').to_return(status: 200, body: { 'id' => 777, 'status' => 'draft' }.to_json)
    end

    describe 'GET index' do
      before { get comfy_admin_substack_blizzard_path(days: 14), headers: admin_headers }

      let(:form) { Nokogiri::HTML(response.body).at_css('#next-repost-suggestion form[action$="/schedule-note"]') }

      it('offers to schedule the suggestion') { expect(form).to be_present }
      it('leaves the time for the page to ask for') { expect(form.at_css('input[name="trigger_at"]')['value']).to be_nil }
      it('asks for a slot of the suggestion’s kind') { expect(form.at_css('input[name="trigger_at"]')['data-next-slot-url']).to end_with 'next-slot?kind=text' }
      it('does not wait for Substack') { expect(a_request(:any, /substack\.com/)).to_not have_been_made }
      it { expect(response.body).to include 'Scheduled Notes' }
      it { expect(response.body).to include 'Nothing scheduled by Blizzard yet.' }
    end

    describe 'GET next_slot' do
      let(:kind) { 'text' }

      before { get comfy_admin_substack_blizzard_next_slot_path(kind: kind), headers: admin_headers }

      it { expect(response.parsed_body).to eq('slot' => '2026-12-19T11:00') }

      context 'for a quotation' do
        let(:kind) { 'quotation' }

        it { expect(response.parsed_body).to eq('slot' => '2026-12-19T11:01') }
      end
    end

    describe 'GET next_slot when Substack is busy' do
      before do
        stub_request(:get, %r{https://substack.com/api/v1/feed/drafts}).to_return(status: 429)
        BlizzardScheduledNote.create!(kind: 'text', categorization_id: categorization.id, uid: 'u0', substack_id: 777,
                                      url: note_url, trigger_at: Time.zone.parse('2026-12-19 11:00'))
        get comfy_admin_substack_blizzard_next_slot_path(kind: 'text'), headers: admin_headers
      end

      it('goes by the Notes Blizzard scheduled itself') { expect(response.parsed_body).to eq('slot' => '2026-12-19T12:00') }
    end

    describe 'POST schedule_note' do
      let(:params) { { categorization_id: categorization.id, uid: 'u0', trigger_at: '2026-12-19T11:00', days: 14 } }

      before { post comfy_admin_substack_blizzard_schedule_note_path(format: :json), params: params, headers: admin_headers }

      it { expect(response).to have_http_status :success }
      it { expect(response.parsed_body['scheduled']).to eq 'Scheduled for Sat 19 Dec, 11:00 am.' }
      it('shows the new Note in the history') { expect(response.parsed_body['history_html']).to include note_url }
      it { expect(BlizzardScheduledNote.sole).to have_attributes(kind: 'text', substack_id: 777, trigger_at: Time.zone.parse('2026-12-19 11:00')) }

      it 'schedules it on Substack in UTC' do
        expect(a_request(:post, 'https://substack.com/api/v1/comment/draft').with(body: hash_including('trigger_at' => '2026-12-18T22:00:00.000Z'))).to have_been_made
      end

      context 'with a quotation, sent back as shown' do
        let!(:quotation) { SubstackQuotation.create!(quotation: 'a gem', comment_url: 'https://x/comment/1') }
        let(:shown) { { 'type' => 'doc', 'content' => [{ 'type' => 'paragraph', 'content' => [{ 'type' => 'text', 'text' => 'as shown' }] }] } }
        let(:params) { { quotation_id: quotation.id, body_json: shown.to_json, trigger_at: '2026-12-19T11:01' } }

        it 'schedules the body the panel showed' do
          expect(a_request(:post, 'https://substack.com/api/v1/comment/draft').with(body: hash_including('bodyJson' => shown))).to have_been_made
        end
      end

      context 'with a time in the past' do
        let(:params) { { categorization_id: categorization.id, uid: 'u0', trigger_at: '2026-12-19T09:00' } }

        it { expect(response).to have_http_status :unprocessable_entity }
        it { expect(response.parsed_body['error']).to include 'at least a minute from now' }
        it { expect(BlizzardScheduledNote.count).to eq 0 }
      end

      context 'with a suggestion that no longer exists' do
        let(:params) { { categorization_id: categorization.id, uid: 'gone', trigger_at: '2026-12-19T11:00' } }

        it { expect(response.parsed_body['error']).to include 'no longer exists' }
      end
    end

    describe 'POST schedule_fill' do
      it 'fills the hours asked for, in the background' do
        expect { post comfy_admin_substack_blizzard_schedule_fill_path, params: { hours: 8, days: 14 }, headers: admin_headers }
          .to have_enqueued_job(BlizzardFillScheduleJob).with(8)
        expect(response).to redirect_to comfy_admin_substack_blizzard_path(days: 14)
      end
    end

    describe 'DELETE cancel_scheduled' do
      let!(:scheduled) do
        BlizzardScheduledNote.create!(kind: 'text', categorization_id: categorization.id, uid: 'u0', substack_id: 777,
                                      url: note_url, trigger_at: Time.zone.parse('2026-12-19 11:00'))
      end
      let!(:delete_stub) { stub_request(:delete, 'https://substack.com/api/v1/comment/777').to_return(status: 200, body: '') }

      before do
        categorization.data['blizzard'][0]['notes'] << { 'url' => note_url, 'timestamp' => '2026-12-18T22:00:00Z', 'likes' => 0 }
        categorization.data_will_change!
        categorization.save!
        delete comfy_admin_substack_blizzard_scheduled_note_path(scheduled, days: 14), headers: admin_headers
      end

      it { expect(delete_stub).to have_been_requested }
      it { expect(scheduled.reload.status).to eq 'cancelled' }
      it { expect(categorization.reload.data['blizzard'][0]['notes'].map { it['url'] }).not_to include note_url }
      it { expect(flash[:success]).to include 'Sat 19 Dec, 11:00 am' }
    end
  end
end
