# frozen_string_literal: true

require 'rails_helper'

# The file library: every picture in a post is uploaded here, mostly through
# Redactor's image manager.
RSpec.describe 'Comfy::Admin::Cms::FilesController', type: :request do
  let!(:site) { create :site }

  def upload(name = 'test_image.jpg', type = 'image/jpeg')
    fixture_file_upload("spec/fixtures/files/#{name}", type)
  end

  def stored_file(label: 'Sunset', **attrs)
    create :comfy_cms_file, site: site, label: label, file: upload, **attrs
  end

  def files_path = comfy_admin_cms_site_files_path(site)

  before { reset_cms_config }

  describe 'GET index' do
    context 'without authentication' do
      before { get files_path }

      it { expect(response).to redirect_to comfy_admin_sign_in_path }
    end

    context 'as the library page' do
      before do
        stored_file(label: 'Sunset')
        get files_path, headers: admin_headers
      end

      it { expect(response).to have_http_status :success }
      it { expect(response.body).to include 'Sunset' }
    end

    context 'filtered by category' do
      before do
        category = create :category, site: site, label: 'Covers', categorized_type: 'Comfy::Cms::File'
        stored_file(label: 'Sunset').categories << category
        stored_file(label: 'Harbour')
        get files_path, params: { categories: 'Covers' }, headers: admin_headers
      end

      it { expect(response.body).to include('Sunset') }
      it { expect(response.body).to_not include('Harbour') }
    end

    context 'for Redactor’s image manager' do
      before do
        stored_file(label: 'Sunset')
        get files_path, params: { source: 'redactor', type: 'image' }, headers: admin_headers
      end

      it 'lists each picture with a thumbnail, its full size and its label' do
        picture = response.parsed_body.sole
        expect(picture['title']).to eq 'Sunset'
        expect(picture['image']).to include 'test_image.jpg'
        expect(picture['thumb']).to include '/rails/active_storage/representations/'
      end
    end

    context 'for Redactor’s file manager' do
      before do
        stored_file(label: 'Sunset')
        get files_path, params: { source: 'redactor', type: 'file' }, headers: admin_headers
      end

      it 'lists each file with its name, link and size' do
        file = response.parsed_body.sole
        expect(file).to include('title' => 'Sunset', 'name' => 'test_image.jpg')
        expect(file['link']).to include 'test_image.jpg'
        expect(file['size']).to match(/\d+(\.\d+)? (Bytes|KB|MB)/)
      end
    end
  end

  describe 'GET new' do
    before { get new_comfy_admin_cms_site_file_path(site), headers: admin_headers }

    it { expect(response).to have_http_status :success }
  end

  describe 'POST create' do
    context 'from the library page' do
      subject(:create_file) { post files_path, params: { file: { label: 'Sunset', file: upload } }, headers: admin_headers }

      it { expect { create_file }.to change { site.files.count }.by 1 }

      it 'opens the new file to edit' do
        create_file
        expect(response).to redirect_to edit_comfy_admin_cms_site_file_path(site, site.files.last)
      end

      it 'stores the upload' do
        create_file
        expect(site.files.last.attachment.filename.to_s).to eq 'test_image.jpg'
      end
    end

    context 'with categories' do
      before do
        create :category, site: site, label: 'Covers', categorized_type: 'Comfy::Cms::File'
        post files_path, params: { file: { file: upload }, categories: ['Covers'] }, headers: admin_headers
      end

      it { expect(site.files.last.categories.map(&:label)).to eq ['Covers'] }
    end

    context 'from Redactor' do
      before { post files_path, params: { source: 'redactor', file: upload }, headers: admin_headers }

      it 'answers with the link Redactor puts in the post' do
        expect(response.parsed_body).to include('filename' => 'test_image.jpg')
        expect(response.parsed_body['filelink']).to include 'test_image.jpg'
      end

      it 'files the upload under “wysiwyg”' do
        expect(site.files.last.categories.map(&:label)).to eq ['wysiwyg']
      end
    end

    context 'from plupload' do
      before { post files_path, params: { source: 'plupload', file: upload }, headers: admin_headers }

      it 'answers with the new file’s row for the library list' do
        expect(response.body).to include "<li data-id='#{site.files.last.id}'>"
      end
    end

    context 'a HEIC photo' do
      before { post files_path, params: { source: 'redactor', file: upload('test_image.heic', 'image/heic') }, headers: admin_headers }

      it 'is stored as a JPEG, which every browser shows' do
        expect(site.files.last.attachment).to have_attributes(content_type: 'image/jpeg')
        expect(response.parsed_body['filename']).to eq 'test_image.jpg'
      end
    end

    context 'without a file' do
      it 'shows the form again from the library page' do
        post files_path, params: { file: { label: 'Nothing' } }, headers: admin_headers
        expect(response).to have_http_status :success
        expect(site.files.count).to eq 0
      end

      it 'refuses it from Redactor' do
        post files_path, params: { source: 'redactor' }, headers: admin_headers
        expect(response).to have_http_status :unprocessable_entity
      end

      it 'refuses it from plupload, saying why' do
        post files_path, params: { source: 'plupload' }, headers: admin_headers
        expect(response).to have_http_status :unprocessable_entity
        expect(response.body).to be_present
      end
    end
  end

  describe 'GET edit' do
    it 'shows the file' do
      get edit_comfy_admin_cms_site_file_path(site, stored_file), headers: admin_headers
      expect(response).to have_http_status :success
    end

    it 'goes back to the library for a file that’s gone' do
      get edit_comfy_admin_cms_site_file_path(site, 0), headers: admin_headers
      expect(response).to redirect_to files_path
      expect(flash[:danger]).to be_present
    end
  end

  describe 'PATCH update' do
    let!(:file) { stored_file(label: 'Sunset') }

    it 'saves a new label' do
      patch comfy_admin_cms_site_file_path(site, file), params: { file: { label: 'Dusk' } }, headers: admin_headers
      expect(response).to redirect_to edit_comfy_admin_cms_site_file_path(site, file)
      expect(file.reload.label).to eq 'Dusk'
    end

    it 'shows the form again for a blank label' do
      patch comfy_admin_cms_site_file_path(site, file), params: { file: { label: '' } }, headers: admin_headers
      expect(response).to have_http_status :success
      expect(file.reload.label).to eq 'Sunset'
    end
  end

  describe 'DELETE destroy' do
    let!(:file) { stored_file }

    it 'deletes it and goes back to the library' do
      expect { delete comfy_admin_cms_site_file_path(site, file), headers: admin_headers }.to change { site.files.count }.by(-1)
      expect(response).to redirect_to files_path
    end

    it 'answers the library’s script with the row to remove' do
      delete comfy_admin_cms_site_file_path(site, file, format: :js), xhr: true, headers: admin_headers
      expect(response.body).to include %(data-id="#{file.id}")
    end
  end

  describe 'PUT reorder' do
    it 'saves the order the files were dragged into' do
      first = stored_file(label: 'First')
      second = stored_file(label: 'Second')
      put reorder_comfy_admin_cms_site_files_path(site), params: { order: [second.id, first.id] }, headers: admin_headers
      expect(response).to have_http_status :ok
      expect([second.reload.position, first.reload.position]).to eq [0, 1]
    end
  end
end
