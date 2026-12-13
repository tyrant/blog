# frozen_string_literal: true

require 'rails_helper'

RSpec.describe 'Comfy::Admin::SubstackPublicationsController', type: :request do
  let!(:site) { create :site }
  let!(:work) { SubstackPublication.create!(key: 'work', name: 'Why won’t it just WORK?', category_label: 'Substack WORK') }

  before { reset_cms_config }

  it 'shows its settings' do
    get edit_comfy_admin_substack_publication_path(work), headers: admin_headers
    expect(response).to have_http_status :success
    expect(response.body).to include 'Why won’t it just WORK?'
  end

  it 'saves its address, subtitle and footer' do
    patch comfy_admin_substack_publication_path(work), headers: admin_headers,
          params: { substack_publication: { publication_host: 'https://work.substack.com/', subtitle: 'Fixed',
                                            footer_json_text: '[{"type":"button"}]' } }
    expect(work.reload).to have_attributes(publication_host: 'work.substack.com', subtitle: 'Fixed',
                                           footer_json: [{ 'type' => 'button' }])
  end

  it 'refuses a footer that isn’t JSON' do
    patch comfy_admin_substack_publication_path(work), headers: admin_headers,
          params: { substack_publication: { footer_json_text: '[oops' } }
    expect(response.body).to include 'Could not save'
  end

  it 'captures its footer from a draft' do
    allow(Substack::TemplateCapturer).to receive(:execute).and_return([{ 'type' => 'button' }])
    post recapture_comfy_admin_substack_publication_path(work), params: { reference_draft_id: '999' }, headers: admin_headers
    expect(Substack::TemplateCapturer).to have_received(:execute).with(draft_id: '999', target: work)
    expect(flash[:success]).to include '1-block footer'
  end
end
