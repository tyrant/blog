# frozen_string_literal: true

require 'rails_helper'

RSpec.describe 'Design switch', type: :request do
  let!(:site) { create :site }
  let!(:layout) { create :layout, site: site }

  describe 'GET /contact' do
    context 'as a visitor' do
      before { get '/contact' }

      it { expect(response.body).to include 'class="redesign' }
      it { expect(response.body).to_not include 'Admin: view the old design' }

      context 'with a stray classic cookie' do
        before do
          cookies[:design] = 'classic'
          get '/contact'
        end

        it { expect(response.body).to include 'class="redesign' }
      end
    end

    context 'as the admin' do
      before do
        admin_headers
        get '/contact'
      end

      it { expect(response.body).to include 'class="redesign' }
      it { expect(response.body).to include 'Admin: view the old design' }
    end

    context 'as the admin who switched back to classic' do
      before do
        admin_headers
        cookies[:design] = 'classic'
        get '/contact'
      end

      it { expect(response.body).to_not include 'class="redesign' }
      it { expect(response.body).to include 'Admin: back to the new design' }
    end

    context 'as the admin with saved reading settings' do
      before do
        admin_headers
        cookies[:reading_settings] = { theme: 'dark', scale: 1.2 }.to_json
        get '/contact'
      end

      it { expect(response.body).to include 'class="redesign dark"' }
      it { expect(response.body).to include 'style="--rs-scale: 1.2"' }
    end
  end

  describe 'PATCH /design-preview' do
    context 'as a visitor' do
      before { patch '/design-preview', params: { design: 'redesign' } }

      it { expect(response).to have_http_status :not_found }
      it { expect(cookies[:design]).to be_nil }
    end

    context 'as the admin switching to classic' do
      before do
        admin_headers
        patch '/design-preview', params: { design: 'classic' }, headers: { 'HTTP_REFERER' => 'http://www.example.com/contact' }
      end

      it { expect(cookies[:design]).to eq 'classic' }
      it { expect(response).to redirect_to 'http://www.example.com/contact' }
    end

    context 'as the admin switching to the redesign' do
      before do
        admin_headers
        patch '/design-preview', params: { design: 'anything' }
      end

      it { expect(cookies[:design]).to eq 'redesign' }
    end
  end
end
