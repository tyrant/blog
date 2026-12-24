# frozen_string_literal: true

require 'rails_helper'

RSpec.describe SubstackSyncConfig do
  # Everything the quotations' wording needs, so saves aren't refused for it.
  let(:wording) { { 'compliment' => %w[spiffy cracking], 'quantity' => %w[bags] } }

  describe '#subtitle_for' do
    let(:site) { create :site }
    let(:post) { create :post, site: site }
    let(:config) { described_class.instance.tap { |c| c.update!(subtitle: 'The subtitle', subtitle_variables_json: wording.to_json) } }

    it 'uses the subtitle for every post' do
      expect(config.subtitle_for(post)).to eq 'The subtitle'
    end

    it 'uses the same subtitle even for Shite Advice posts' do
      BlogPostTag.without_mirror { post.tags << Tag.create!(name: 'Shite Advice') }
      expect(config.subtitle_for(post)).to eq 'The subtitle'
    end

    context 'with template variables' do
      let(:config) do
        described_class.instance.tap do |c|
          c.update!(subtitle: 'Subtitle: {{ x }}', subtitle_variables_json: wording.merge('x' => ['only']).to_json)
        end
      end

      it 'renders the subtitle template with a random variable pick' do
        expect(config.subtitle_for(post)).to eq 'Subtitle: only'
      end
    end

    # As with a value saved before the check on save existed.
    context 'with variables stored that leave a gap' do
      before { config.update_columns(subtitle: 'Hi {{ kin }}', subtitle_variables_json: "{'kin': ['aunt']}") }

      it 'raises rather than send the subtitle with raw tokens' do
        expect { config.subtitle_for(post) }
          .to raise_error(Substack::SubtitleTemplate::MissingVariables, /\ASexyverse Advice's subtitle variables aren't valid JSON/)
      end
    end
  end

  describe 'normalizing subtitle_variables_json on save' do
    subject(:config) { described_class.instance }

    it 'sorts each array alphabetically (case-insensitive)' do
      config.update!(subtitle_variables_json: wording.merge('x' => %w[baz Bar apple]).to_json)
      expect(config.reload.subtitle_variables['x']).to eq %w[apple Bar baz]
    end

    it 'pretty-prints with each entry on its own line' do
      config.update!(subtitle_variables_json: { 'compliment' => %w[b a], 'quantity' => %w[bags] }.to_json)
      expect(config.reload.subtitle_variables_json)
        .to eq %({\n  "compliment": [\n    "a",\n    "b"\n  ],\n  "quantity": [\n    "bags"\n  ]\n})
    end

    it 'does not sort the object keys, only the arrays' do
      config.update!(subtitle_variables_json: { 'z' => ['1'], **wording, 'a' => ['2'] }.to_json)
      expect(config.reload.subtitle_variables.keys).to eq %w[z compliment quantity a]
    end
  end

  describe 'checking the subtitle variables on save' do
    subject(:config) { described_class.instance }

    def messages = config.errors.full_messages

    it 'accepts variables with everything the subtitle and quotations use' do
      config.assign_attributes(subtitle: 'Most {{ compliment }}', subtitle_variables_json: wording.to_json)
      expect(config).to be_valid
    end

    it 'refuses invalid JSON, quoting the spot but not the parser\'s line number' do
      config.subtitle_variables_json = %({\n  "kin": [\n    "aunt",\n    'uncle'\n  ]\n})
      expect(config).to_not be_valid
      expect(messages).to eq ["Subtitle variables aren't valid JSON (unexpected character: ''uncle'')"]
    end

    it 'refuses JSON that isn\'t an object' do
      config.subtitle_variables_json = '[1, 2]'
      expect(config).to_not be_valid
      expect(messages.first).to start_with 'Subtitle variables must be a JSON object of lists'
    end

    it 'refuses a {{ variable }} in the subtitle with no values' do
      config.assign_attributes(subtitle: 'Hi {{ kin }}', subtitle_variables_json: wording.merge('kin' => []).to_json)
      expect(config).to_not be_valid
      expect(messages).to eq ['Subtitle variables have no “kin” values for the subtitle’s {{ kin }}']
    end

    it 'refuses too few compliments or no quantity, which the quotations\' wording needs' do
      config.subtitle_variables_json = { 'compliment' => ['spiffy'] }.to_json
      expect(config).to_not be_valid
      expect(messages).to eq ['Subtitle variables need at least 2 “compliment” values for the quotations’ wording',
                              'Subtitle variables need at least 1 “quantity” value for the quotations’ wording']
    end

    it 'refuses blank variables, which leave the quotations no wording' do
      config.update_column(:subtitle_variables_json, wording.to_json)
      config.subtitle_variables_json = ''
      expect(config).to_not be_valid
    end

    it 'checks a change to the subtitle alone too' do
      config.update_column(:subtitle_variables_json, wording.to_json)
      config.subtitle = '{{ missing }}'
      expect(config).to_not be_valid
    end

    it 'lets other settings save past a value stored before the check' do
      config.update_column(:subtitle_variables_json, 'not json')
      expect { config.update!(reviews_page_size: 15) }.to_not raise_error
    end
  end

  describe '#subtitle_variables' do
    subject(:config) { described_class.instance }

    it 'parses the JSON into a hash' do
      config.subtitle_variables_json = '{"x":["a","b"]}'
      expect(config.subtitle_variables).to eq('x' => %w[a b])
    end

    it 'is an empty hash when blank' do
      config.subtitle_variables_json = nil
      expect(config.subtitle_variables).to eq({})
    end

    it 'is an empty hash on invalid JSON' do
      config.subtitle_variables_json = 'not json'
      expect(config.subtitle_variables).to eq({})
    end

    it 'is an empty hash when the JSON is not an object' do
      config.subtitle_variables_json = '[1,2,3]'
      expect(config.subtitle_variables).to eq({})
    end
  end

  describe 'validations' do
    subject(:config) { described_class.instance }

    it 'is valid with a nil footer' do
      config.footer_json = nil
      expect(config).to be_valid
    end

    it 'is valid with an array footer' do
      config.footer_json = [{ 'type' => 'button' }]
      expect(config).to be_valid
    end

    it 'is invalid when the footer is not an array' do
      config.footer_json = { 'type' => 'button' }
      expect(config).to_not be_valid
    end

    it 'is invalid with a zero rotation interval' do
      config.quotation_rotation_days = 0
      expect(config).to_not be_valid
    end

    it 'is invalid with a non-integer rotation interval' do
      config.quotation_rotation_days = 1.5
      expect(config).to_not be_valid
    end

    it 'defaults reviews_page_size to 20' do
      expect(described_class.instance.reviews_page_size).to eq 20
    end

    it 'is valid with a positive integer reviews page size' do
      config.reviews_page_size = 15
      expect(config).to be_valid
    end

    it 'is invalid with a zero reviews page size' do
      config.reviews_page_size = 0
      expect(config).to_not be_valid
    end

    it 'is invalid with a non-integer reviews page size' do
      config.reviews_page_size = 2.5
      expect(config).to_not be_valid
    end
  end

  describe '#quotation_rotation_due?' do
    subject(:config) { described_class.instance }

    it 'is due when never rotated' do
      config.quotations_rotated_at = nil
      expect(config.quotation_rotation_due?).to be true
    end

    it 'is due once the interval has elapsed' do
      config.update!(quotation_rotation_days: 7, quotations_rotated_at: 8.days.ago)
      expect(config.quotation_rotation_due?).to be true
    end

    it 'is not due within the interval' do
      config.update!(quotation_rotation_days: 7, quotations_rotated_at: 2.days.ago)
      expect(config.quotation_rotation_due?).to be false
    end
  end

  describe '#footer_json_text' do
    subject(:config) { described_class.instance }

    it 'renders the footer as pretty JSON' do
      config.footer_json = [{ 'type' => 'button' }]
      expect(config.footer_json_text).to eq JSON.pretty_generate([{ 'type' => 'button' }])
    end

    it 'defaults to an empty array when unset' do
      config.footer_json = nil
      expect(config.footer_json_text).to eq "[]"
    end
  end

  describe '#footer_json_text=' do
    subject(:config) { described_class.instance }

    it 'parses valid JSON into footer_json' do
      config.footer_json_text = '[{"type":"button"}]'
      expect(config.footer_json).to eq [{ 'type' => 'button' }]
    end

    it 'marks the record invalid on unparseable JSON' do
      config.footer_json_text = 'not json'
      expect(config).to_not be_valid
    end
  end

  describe 'session health' do
    subject(:config) { described_class.instance }

    describe '#note_session_failure!' do
      it 'flips a healthy session to unhealthy with the message' do
        config.note_session_failure!('cookie rejected (403)')
        expect(config.reload.session_healthy?).to be false
      end

      it 'records the error message' do
        config.note_session_failure!('cookie rejected (403)')
        expect(config.reload.session_error).to eq 'cookie rejected (403)'
      end

      it 'does not write when already unhealthy (transition-only)' do
        config.update_columns(session_healthy: false, session_error: 'old', session_checked_at: 1.day.ago)
        expect { config.note_session_failure!('new') }.to_not change { config.reload.session_error }
      end
    end

    describe '#note_session_recovery!' do
      before { config.update_columns(session_healthy: false, session_error: 'dead', session_checked_at: 1.day.ago) }

      it 'flips an unhealthy session back to healthy' do
        config.note_session_recovery!
        expect(config.reload.session_healthy?).to be true
      end

      it 'clears the error' do
        config.note_session_recovery!
        expect(config.reload.session_error).to be_nil
      end

      it 'does not write when already healthy (transition-only)' do
        config.update_columns(session_healthy: true, session_error: nil, session_checked_at: 1.day.ago)
        expect { config.note_session_recovery! }.to_not change { config.reload.session_checked_at }
      end
    end

    describe '#record_check!' do
      it 'stamps the checked-at time' do
        config.record_check!(healthy: true)
        expect(config.reload.session_checked_at).to be_present
      end

      it 'records an unhealthy check with its error' do
        config.record_check!(healthy: false, error: 'boom')
        expect(config.reload).to have_attributes(session_healthy: false, session_error: 'boom')
      end
    end
  end

  describe '#reviews_page_ids' do
    subject(:config) { described_class.instance }

    it 'is empty when no page-1 id is configured' do
      config.update!(reviews_draft_id: nil, reviews_extra_draft_ids: [222])
      expect(config.reviews_page_ids).to eq []
    end

    it 'is page 1 alone when no extra pages exist' do
      config.update!(reviews_draft_id: 111)
      expect(config.reviews_page_ids).to eq [111]
    end

    it 'orders page 1 ahead of the extra pages' do
      config.update!(reviews_draft_id: 111, reviews_extra_draft_ids: [222, 333])
      expect(config.reviews_page_ids).to eq [111, 222, 333]
    end
  end

  describe '#add_reviews_page_id!' do
    subject(:config) { described_class.instance.tap { |c| c.update!(reviews_draft_id: 111) } }

    it 'appends the id to the extra pages' do
      config.add_reviews_page_id!(222)
      expect(config.reload.reviews_extra_draft_ids).to eq [222]
    end

    it 'preserves earlier extra pages' do
      config.update!(reviews_extra_draft_ids: [222])
      config.add_reviews_page_id!(333)
      expect(config.reload.reviews_page_ids).to eq [111, 222, 333]
    end
  end

  describe '#reviews_page_synced?' do
    subject(:config) { described_class.instance }

    before { config.record_reviews_page_fingerprint!(1, 'abc') }

    it { expect(config.reviews_page_synced?(1)).to be true }
    it { expect(config.reviews_page_synced?(2)).to be false }
  end

  describe '#reviews_listed_page_count' do
    let(:config) { described_class.instance }
    # Three pages of quotations: 2 + 2 + 1.
    let(:groups) { [%w[a b], %w[c d], %w[e]] }

    before { config.update!(reviews_draft_id: 1, reviews_extra_draft_ids: [2]) }

    it('counts the pages that exist, not every page the quotations would fill') { expect(config.reviews_listed_page_count(groups)).to eq 2 }
    it('adds a page about to be synced') { expect(config.reviews_listed_page_count(groups, including: 3)).to eq 3 }
    it('never counts past the quotations') { expect(config.reviews_listed_page_count(groups.first(1))).to eq 1 }
    it('ignores an including that is already there') { expect(config.reviews_listed_page_count(groups, including: 1)).to eq 2 }
  end

  describe '#review_url' do
    subject(:config) { described_class.instance.tap { |c| c.update!(publication_host: 'mikeyclarke.substack.com', reviews_page_size: 20) } }

    it { expect(config.review_url(78)).to eq 'https://mikeyclarke.substack.com/p/reviews-page-4?open=false#%C2%A778' }
    it { expect(config.review_url(1)).to eq 'https://mikeyclarke.substack.com/p/reviews?open=false#%C2%A71' }
    it { expect(config.review_url(20)).to eq 'https://mikeyclarke.substack.com/p/reviews?open=false#%C2%A720' }
    it { expect(config.review_url(21)).to eq 'https://mikeyclarke.substack.com/p/reviews-page-2?open=false#%C2%A721' }
  end

  describe '.reviews_page_slug' do
    it { expect(described_class.reviews_page_slug(1)).to eq 'reviews' }
    it { expect(described_class.reviews_page_slug(3)).to eq 'reviews-page-3' }
  end

  describe '.instance' do
    it { expect(described_class.instance).to be_persisted }

    it 'returns the same singleton row' do
      expect(described_class.instance.id).to eq described_class.instance.id
    end

    it 'creates the singleton even though footer_json is blank' do
      expect { described_class.instance }.to_not raise_error
    end
  end

  describe 'the Section' do
    let(:site) { create :site }
    let(:post) { create :post, site: site }
    let(:config) { described_class.instance }

    def tag(*names)
      BlogPostTag.without_mirror { names.each { post.tags << Tag.find_or_create_by!(name: it) } }
    end

    context 'before one is set' do
      before { tag 'Whimsy' }

      it 'files nothing into it and leaves drafts’ Sections alone' do
        expect(config.in_section?(post)).to be false
        expect(config.section_attrs_for(post)).to eq({})
      end
    end

    context 'once one is set' do
      before { config.update!(section_id: 77) }

      it 'files a post with its tag into it' do
        tag 'whimsy'
        expect(config.section_attrs_for(post)).to eq(draft_section_id: 77, section_chosen: true)
      end

      it 'files any other post into the main stream' do
        expect(config.section_attrs_for(post)).to eq(draft_section_id: nil, section_chosen: true)
      end

      it 'keeps an advice post in the main stream even with the Section’s tag' do
        tag 'Whimsy', 'Shite Advice'
        expect(config.in_section?(post)).to be false
      end

      it 'follows a changed Section tag' do
        config.update!(section_tag: 'Musings')
        tag 'Musings'
        expect(config.in_section?(post)).to be true
      end
    end
  end

  describe 'as a destination' do
    it 'is the main publication, recorded as Substack categorizations' do
      expect(described_class.instance).to have_attributes(name: 'Sexyverse Advice', category_label: 'Substack',
                                                          'quotations?': true, 'free_only?': false)
    end
  end
end
