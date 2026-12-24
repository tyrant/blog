# frozen_string_literal: true

require 'rails_helper'

# The categories widget beside the file library and the post list: it adds,
# renames and deletes categories in place, answering each request with script.
RSpec.describe 'Comfy::Admin::Cms::CategoriesController', type: :request do
  let!(:site) { create :site }
  let!(:category) { create :category, site: site, label: 'Covers', categorized_type: 'Comfy::Cms::File' }

  def categories_path = comfy_admin_cms_site_categories_path(site, format: :js)
  def category_path(record = category) = comfy_admin_cms_site_category_path(site, record, format: :js)

  before { reset_cms_config }

  describe 'without authentication' do
    before { post categories_path, params: { category: { label: 'Maps', categorized_type: 'Comfy::Cms::File' } }, xhr: true }

    it { expect(site.categories.find_by(label: 'Maps')).to be_nil }
  end

  describe 'GET edit' do
    before { get edit_comfy_admin_cms_site_category_path(site, category, format: :js), xhr: true, headers: admin_headers }

    it 'swaps the category for a form to rename it' do
      expect(response.body).to include('edit-category').and include('Covers')
    end
  end

  describe 'POST create' do
    def create_category(label)
      post categories_path, params: { category: { label: label, categorized_type: 'Comfy::Cms::File' } },
                            xhr: true, headers: admin_headers
    end

    it 'adds the category and answers with its row' do
      expect { create_category('Maps') }.to change { site.categories.count }.by 1
      expect(response.body).to include 'Maps'
    end

    it 'adds nothing for a label already in use' do
      expect { create_category('Covers') }.to_not(change { site.categories.count })
      expect(response).to have_http_status :ok
    end
  end

  describe 'PATCH update' do
    it 'renames it' do
      patch category_path, params: { category: { label: 'Book covers' } }, xhr: true, headers: admin_headers
      expect(category.reload.label).to eq 'Book covers'
      expect(response.body).to include 'Book covers'
    end

    it 'keeps the old label when the new one is blank' do
      patch category_path, params: { category: { label: '' } }, xhr: true, headers: admin_headers
      expect(category.reload.label).to eq 'Covers'
      expect(response).to have_http_status :ok
    end
  end

  describe 'DELETE destroy' do
    it 'deletes it and answers with the rows to remove' do
      expect { delete category_path, xhr: true, headers: admin_headers }.to change { site.categories.count }.by(-1)
      expect(response.body).to include "#comfy_cms_category_#{category.id}"
    end

    it 'does nothing for a category that’s gone' do
      delete comfy_admin_cms_site_category_path(site, 0, format: :js), xhr: true, headers: admin_headers
      expect(response).to have_http_status :ok
      expect(site.categories.count).to eq 1
    end
  end
end
