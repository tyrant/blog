# frozen_string_literal: true

require 'rails_helper'

RSpec.describe 'Comfy::Admin::SubstackSyncConfigsController', type: :request do
  let!(:site) { create :site }

  before { reset_cms_config }

  describe 'GET edit' do
    before { get edit_comfy_admin_substack_sync_config_path, headers: admin_headers }

    it { expect(response).to have_http_status :success }
    it { expect(response.body).to include 'Substack Sync Settings' }
  end

  describe 'GET edit — subtitle template tools' do
    before { get edit_comfy_admin_substack_sync_config_path, headers: admin_headers }

    it 'renders the variables JSON textarea with the expected id' do
      expect(response.body).to match(/id=['"]substack_sync_config_subtitle_variables_json['"]/)
    end

    it 'gives the variables textarea the CodeMirror JSON treatment' do
      tag = response.body[/<textarea[^>]*subtitle_variables_json[^>]*>/]
      expect(tag).to include 'cms-cm-mode'
    end

    it 'wraps the variables editor in .json-fields for the smaller font' do
      expect(response.body).to include 'json-fields'
    end

    it 'renders a generate-sample button wired to the template field' do
      expect(response.body).to match(/data-template-field=['"]substack_sync_config_subtitle['"]/)
    end

    it 'wires the sample button to the variables field' do
      expect(response.body).to match(/data-variables-field=['"]substack_sync_config_subtitle_variables_json['"]/)
    end
  end

  describe 'GET edit with an unhealthy session' do
    before do
      SubstackSyncConfig.instance.update_columns(session_healthy: false, session_error: 'cookie rejected', session_checked_at: Time.current)
      get edit_comfy_admin_substack_sync_config_path, headers: admin_headers
    end

    it { expect(response.body).to include 'Session cookie rejected' }
  end

  describe 'the needs-publishing list' do
    let!(:pending) { SubstackPendingPublish.create!(draft_id: 42, title: 'Stuck Post') }
    let!(:other) { SubstackPendingPublish.create!(draft_id: 43, title: 'Other Post') }

    it 'lists pending posts on the settings page' do
      allow(SubstackPendingPublish).to receive(:reconcile!)
      get edit_comfy_admin_substack_sync_config_path, headers: admin_headers
      expect(response.body).to include('Stuck Post', '/publish/post/42', '2 Substack posts')
    end

    it 'drops posts already Updated in Substack before listing them' do
      client = instance_double(Substack::Client)
      allow(Substack::Client).to receive(:new).and_return(client)
      allow(client).to receive(:get_draft).with(42).and_return('is_published' => true, 'body' => '{}', 'draft_body' => '{}')
      allow(client).to receive(:get_draft).with(43).and_return('is_published' => true, 'body' => '{}', 'draft_body' => '{"x":1}')
      get edit_comfy_admin_substack_sync_config_path, headers: admin_headers
      expect(response.body).to include('Other Post', '1 Substack post ')
      expect(response.body).to_not include 'Stuck Post'
    end

    it 'dismisses one' do
      post dismiss_pending_publish_comfy_admin_substack_sync_config_path(id: pending.id), headers: admin_headers
      expect(SubstackPendingPublish.pluck(:draft_id)).to eq [43]
    end

    it 'clears them all' do
      post clear_pending_publishes_comfy_admin_substack_sync_config_path, headers: admin_headers
      expect(SubstackPendingPublish.count).to eq 0
    end
  end

  describe 'POST check_connection' do
    context 'a valid cookie' do
      before do
        allow(Substack::HealthCheck).to receive(:execute).and_return(Substack::HealthCheck::Result.new(status: :ok, message: 'ok'))
        post check_connection_comfy_admin_substack_sync_config_path, headers: admin_headers
      end

      it { expect(response).to redirect_to edit_comfy_admin_substack_sync_config_path }
      it { expect(flash[:success]).to be_present }
    end

    context 'an expired cookie' do
      before do
        allow(Substack::HealthCheck).to receive(:execute).and_return(Substack::HealthCheck::Result.new(status: :auth_failed, message: 'dead'))
        post check_connection_comfy_admin_substack_sync_config_path, headers: admin_headers
      end

      it { expect(flash[:danger]).to be_present }
    end

    context 'an inconclusive check' do
      before do
        allow(Substack::HealthCheck).to receive(:execute).and_return(Substack::HealthCheck::Result.new(status: :inconclusive, message: 'timeout'))
        post check_connection_comfy_admin_substack_sync_config_path, headers: admin_headers
      end

      it { expect(flash[:warning]).to be_present }
    end
  end

  describe 'PATCH update' do
    # Already in the order saving sorts lists into.
    let(:wording) { { 'compliment' => %w[cracking spiffy], 'quantity' => %w[bags] } }

    context 'with valid params' do
      before do
        patch comfy_admin_substack_sync_config_path,
          params: { substack_sync_config: { subtitle: 'New sub', subtitle_variables_json: wording.to_json,
                                            footer_json_text: '[{"type":"button"}]' } },
          headers: admin_headers
      end

      it { expect(response).to redirect_to edit_comfy_admin_substack_sync_config_path }
      it { expect(SubstackSyncConfig.instance.subtitle).to eq 'New sub' }
      it { expect(SubstackSyncConfig.instance.footer_json).to eq [{ 'type' => 'button' }] }
    end

    context 'with a rotation interval' do
      before do
        patch comfy_admin_substack_sync_config_path,
          params: { substack_sync_config: { quotation_rotation_days: '3', footer_json_text: '[]' } },
          headers: admin_headers
      end

      it { expect(SubstackSyncConfig.instance.quotation_rotation_days).to eq 3 }
    end

    context 'with a reviews draft id' do
      before do
        patch comfy_admin_substack_sync_config_path,
          params: { substack_sync_config: { reviews_draft_id: '207698961', footer_json_text: '[]' } },
          headers: admin_headers
      end

      it { expect(SubstackSyncConfig.instance.reviews_draft_id).to eq 207698961 }
    end

    context 'with subtitle template variables' do
      before do
        patch comfy_admin_substack_sync_config_path,
          params: { substack_sync_config: { subtitle_variables_json: wording.merge('x' => ['a']).to_json, footer_json_text: '[]' } },
          headers: admin_headers
      end

      it { expect(SubstackSyncConfig.instance.subtitle_variables).to eq wording.merge('x' => ['a']) }
    end

    context 'with invalid subtitle variables JSON' do
      before do
        SubstackSyncConfig.instance.update!(subtitle_variables_json: wording.to_json)
        patch comfy_admin_substack_sync_config_path,
          params: { substack_sync_config: { subtitle_variables_json: %({"compliment": ['spiffy']}), footer_json_text: '[]' } },
          headers: admin_headers
      end

      it { expect(response).to have_http_status :success }
      it { expect(CGI.unescapeHTML(response.body)).to include "Subtitle variables aren't valid JSON" }
      it { expect(SubstackSyncConfig.instance.subtitle_variables).to eq wording }
    end

    context 'with invalid footer JSON' do
      before do
        patch comfy_admin_substack_sync_config_path,
          params: { substack_sync_config: { subtitle: 'x', footer_json_text: 'not json' } },
          headers: admin_headers
      end

      it { expect(response).to have_http_status :success }
      it { expect(response.body).to include 'must be valid JSON' }
    end
  end

  describe 'POST recapture' do
    before do
      allow(Substack::TemplateCapturer).to receive(:execute).and_return([{ 'type' => 'button' }])
      post recapture_comfy_admin_substack_sync_config_path,
        params: { reference_draft_id: '999' }, headers: admin_headers
    end

    it { expect(response).to redirect_to edit_comfy_admin_substack_sync_config_path }

    it 'invokes the capturer with the given draft id' do
      expect(Substack::TemplateCapturer).to have_received(:execute).with(draft_id: '999')
    end
  end

  describe 'POST sync_all' do
    before do
      allow(SyncAllSubstackPostsJob).to receive(:perform_later)
      post sync_all_comfy_admin_substack_sync_config_path, headers: admin_headers
    end

    it { expect(response).to redirect_to edit_comfy_admin_substack_sync_config_path }

    it 'enqueues the bulk sync job' do
      expect(SyncAllSubstackPostsJob).to have_received(:perform_later)
    end
  end

  describe 'without authentication' do
    before { get edit_comfy_admin_substack_sync_config_path }

    it { expect(response).to redirect_to comfy_admin_sign_in_path }
  end

  describe 'the Section' do
    it 'saves its id, name and tag' do
      patch comfy_admin_substack_sync_config_path, headers: admin_headers,
            params: { substack_sync_config: { section_id: '77', section_name: 'BS', section_tag: 'Whimsy' } }
      expect(SubstackSyncConfig.instance).to have_attributes(section_id: 77, section_name: 'BS', section_tag: 'Whimsy')
    end

    it 'looks up the Sections on Substack' do
      client = instance_double(Substack::Client, sections: [{ 'id' => 77, 'name' => 'BS' }])
      allow(Substack::Client).to receive(:new).and_return(client)
      post lookup_sections_comfy_admin_substack_sync_config_path, headers: admin_headers
      expect(flash[:success]).to eq 'Sections: BS (id 77).'
    end

    it 'says when there are none' do
      allow(Substack::Client).to receive(:new).and_return(instance_double(Substack::Client, sections: []))
      post lookup_sections_comfy_admin_substack_sync_config_path, headers: admin_headers
      expect(flash[:warning]).to include 'no Sections'
    end
  end

  describe 'the other publications' do
    let!(:work) { SubstackPublication.create!(key: 'work', name: 'WORK', category_label: 'Substack WORK') }

    it 'links to each one’s settings' do
      get edit_comfy_admin_substack_sync_config_path, headers: admin_headers
      expect(response.body).to include edit_comfy_admin_substack_publication_path(work)
    end

    it 'names a pending draft’s publication' do
      SubstackSyncConfig.instance.update_column(:publication_host, 'pub.substack.com')
      work.update!(publication_host: 'work.substack.com')
      SubstackPendingPublish.create!(draft_id: 7, title: 'A tech post', publication_host: 'work.substack.com')
      allow(SubstackPendingPublish).to receive(:reconcile!)
      get edit_comfy_admin_substack_sync_config_path, headers: admin_headers
      item = Nokogiri::HTML(response.body).css('li').find { it.text.include?('A tech post') }
      expect(item.at_css('a')['href']).to eq 'https://work.substack.com/publish/post/7'
      expect(item.at_css('.badge').text).to eq 'WORK'
    end
  end
end
