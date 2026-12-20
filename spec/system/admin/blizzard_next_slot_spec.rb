# frozen_string_literal: true

require 'rails_helper'

RSpec.describe 'Blizzard suggested time', type: :system do
  let!(:site) { create :site }
  let!(:layout) { create :layout, site: site }
  let!(:blog_post) { create :post, site: site, layout: layout }
  let!(:category) { create :category, site: site, label: 'Substack' }
  let!(:categorization) do
    create :categorization, category: category, categorized: blog_post, url: 'https://mikeyclarke.substack.com/p/canonical', data: {
      'blizzard' => [{ 'uid' => 'u0', 'text' => 'group text', 'body_json' => { 'type' => 'doc' },
                       'notes' => [{ 'url' => 'https://substack.com/profile/1-me/note/c-111', 'timestamp' => 90.days.ago.iso8601 }] }]
    }
  end

  let(:substack_answer) { Queue.new }
  let(:time_field) { find('#next-repost-suggestion input[name="trigger_at"]') }
  let(:slot) { Time.zone.local(2027, 1, 5, 11, 0) }

  before do
    answer = substack_answer
    allow_any_instance_of(Substack::Blizzard::SlotFinder).to receive(:next_free) { answer.pop.call }
    sign_in_admin_in_browser
    visit "http://#{Capybara.server_host}:#{Capybara.server_port}/admin/substack-blizzard"
  end

  after { substack_answer.close }

  context 'while Substack is still answering' do
    after { substack_answer << -> { slot } }

    it { expect(page).to have_text 'Finding the next free time…' }
    it { expect(time_field.value).to be_empty }
  end

  context 'once Substack has answered' do
    before do
      substack_answer << -> { slot }
      expect(page).to have_no_text 'Finding the next free time…'
    end

    it { expect(time_field.value).to eq '2027-01-05T11:00' }

    it 'finds a time for the next suggestion too' do
      find('.regenerate-suggestion', text: 'Text group').click
      expect(page).to have_text 'Finding the next free time…'
      substack_answer << -> { slot + 1.hour }
      expect(page).to have_field 'trigger_at', with: '2027-01-05T12:00'
    end
  end

  context 'with a time typed before Substack answers' do
    before do
      page.execute_script("arguments[0].value = '2027-02-01T09:30'", time_field)
      substack_answer << -> { slot }
      expect(page).to have_no_text 'Finding the next free time…'
    end

    it { expect(time_field.value).to eq '2027-02-01T09:30' }
  end

  context 'when no time can be found' do
    around do |example|
      Capybara.raise_server_errors = false
      example.run
    ensure
      Capybara.raise_server_errors = true
    end

    before { substack_answer << -> { raise 'boom' } }

    it { expect(page).to have_text 'Couldn’t find a free time. Pick one yourself.' }
  end
end
