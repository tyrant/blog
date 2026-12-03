# frozen_string_literal: true

require 'rails_helper'

RSpec.describe 'Comfy::Admin::TagsController', type: :request do
  let!(:site) { create :site }

  before { reset_cms_config }

  describe 'GET index' do
    before do
      Tag.create!(name: 'writing', substack_tag_id: 'uuid-1')
      get comfy_admin_tags_path, headers: admin_headers
    end

    it { expect(response).to have_http_status :success }
    it { expect(response.body).to include 'writing' }
    it { expect(response.body).to include '<title>Comfy: Tags</title>' }
  end

  describe 'GET index as JSON' do
    let(:names) { response.parsed_body.pluck('name') }

    before do
      %w[writing NSFW Whimsy].each { |name| Tag.create!(name: name) }
      get comfy_admin_tags_path(format: :json, q: search), headers: admin_headers
    end

    context 'without a search term' do
      let(:search) { nil }

      it { expect(names).to eq %w[NSFW Whimsy writing] }
      it { expect(response.parsed_body.first.keys).to contain_exactly('id', 'name') }
    end

    context 'with a search term' do
      let(:search) { 'WRI' }

      it { expect(names).to eq %w[writing] }
    end
  end

  describe 'POST create' do
    it 'creates a tag' do
      expect { post comfy_admin_tags_path, params: { tag: { name: 'comedy' } }, headers: admin_headers }
        .to change(Tag, :count).by(1)
    end

    it 're-renders on a blank name' do
      post comfy_admin_tags_path, params: { tag: { name: '' } }, headers: admin_headers
      expect(response).to have_http_status :success
    end
  end

  describe 'POST create as JSON' do
    def create_tag(name)
      post comfy_admin_tags_path(format: :json), params: { tag: { name: name } }, as: :json, headers: admin_headers
    end

    it 'creates the tag' do
      expect { create_tag('comedy') }.to change(Tag, :count).by(1)
    end

    context 'with a new name' do
      before { create_tag('comedy') }

      it { expect(response).to have_http_status :created }
      it { expect(response.parsed_body).to eq('id' => Tag.last.id, 'name' => 'comedy') }
    end

    context 'with a taken name' do
      before do
        Tag.create!(name: 'Comedy')
        create_tag('comedy')
      end

      it { expect(response).to have_http_status :unprocessable_content }
      it { expect(response.parsed_body['errors']).to eq ['Name has already been taken'] }
    end
  end

  describe 'PATCH update' do
    let!(:tag) { Tag.create!(name: 'comdey') }

    it 'renames the tag' do
      patch comfy_admin_tag_path(tag), params: { tag: { name: 'comedy' } }, headers: admin_headers
      expect(tag.reload.name).to eq 'comedy'
    end
  end

  describe 'DELETE destroy' do
    let!(:tag) { Tag.create!(name: 'comedy', substack_tag_id: 'uuid-1') }
    let!(:post_record) { create :post, site: site }

    before do
      allow(Substack::TagMirror).to receive(:unassign)
      BlogPostTag.without_mirror { post_record.tags << tag }
    end

    it 'deletes the tag' do
      expect { delete comfy_admin_tag_path(tag), headers: admin_headers }.to change(Tag, :count).by(-1)
    end

    it 'does not bulk-unassign the tag on Substack' do
      delete comfy_admin_tag_path(tag), headers: admin_headers
      expect(Substack::TagMirror).to_not have_received(:unassign)
    end
  end

  describe 'without authentication' do
    before { get comfy_admin_tags_path }

    it { expect(response).to redirect_to comfy_admin_sign_in_path }
  end
end
