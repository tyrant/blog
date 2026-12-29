# frozen_string_literal: true

require 'rails_helper'

RSpec.describe Substack::Client do

  subject(:client) { described_class.new(session_cookie: cookie) }

  let(:cookie) { 'sess-abc' }

  describe '#get_note' do
    let!(:stub) do
      stub_request(:get, 'https://substack.com/api/v1/reader/comment/123')
        .with(headers: { 'Cookie' => 'substack.sid=sess-abc' })
        .to_return(status: 200, body: { 'comment' => { 'id' => 123 } }.to_json)
    end

    it { expect(client.get_note(123)).to eq({ 'comment' => { 'id' => 123 } }) }

    it 'sends the session cookie' do
      client.get_note(123)
      expect(stub).to have_been_requested
    end
  end

  describe '#create_note' do
    let(:body_json) { { 'type' => 'doc', 'content' => [] } }
    let!(:stub) do
      stub_request(:post, 'https://substack.com/api/v1/comment/feed')
        .with(body: hash_including('bodyJson' => body_json, 'tabId' => 'for-you'))
        .to_return(status: 200, body: { 'id' => 999 }.to_json)
    end

    it { expect(client.create_note(body_json)).to eq({ 'id' => 999 }) }

    it 'posts the bodyJson payload' do
      client.create_note(body_json)
      expect(stub).to have_been_requested
    end
  end

  describe '#create_note with attachments' do
    let!(:stub) do
      stub_request(:post, 'https://substack.com/api/v1/comment/feed')
        .with(body: hash_including('attachmentIds' => ['att-1']))
        .to_return(status: 200, body: '{}')
    end

    it 'includes attachmentIds in the payload' do
      client.create_note({ 'type' => 'doc' }, attachment_ids: ['att-1'])
      expect(stub).to have_been_requested
    end
  end

  describe '#create_note_draft' do
    let(:body_json) { { 'type' => 'doc', 'content' => [] } }
    let!(:stub) do
      stub_request(:post, 'https://substack.com/api/v1/comment/draft')
        .with(body: { 'bodyJson' => body_json, 'surface' => 'profile', 'replyMinimumRole' => 'everyone',
                      'trigger_at' => '2027-01-17T23:00:00.000Z', 'attachmentIds' => ['att-1'] })
        .to_return(status: 200, body: { 'id' => 777, 'status' => 'draft' }.to_json)
    end

    it 'schedules it in UTC' do
      client.create_note_draft(body_json, trigger_at: Time.find_zone('Pacific/Auckland').parse('2027-01-18 12:00'), attachment_ids: ['att-1'])
      expect(stub).to have_been_requested
    end
  end

  describe '#note_drafts' do
    before do
      stub_request(:get, 'https://substack.com/api/v1/feed/drafts?limit=50&cursor=abc')
        .to_return(status: 200, body: { 'drafts' => [], 'hasMore' => false }.to_json)
    end

    it { expect(client.note_drafts('abc')).to eq('drafts' => [], 'hasMore' => false) }
  end

  describe '#create_attachment' do
    before do
      stub_request(:post, 'https://substack.com/api/v1/comment/attachment')
        .with(body: hash_including('url' => 'https://x.com/p/y', 'type' => 'link'))
        .to_return(status: 200, body: { 'id' => 'att-9' }.to_json)
    end

    it { expect(client.create_attachment('https://x.com/p/y')).to eq 'att-9' }
  end

  describe '#subscriptions_page' do
    let!(:first) do
      stub_request(:get, 'https://substack.com/api/v1/subscriptions/page_v2')
        .to_return(status: 200, body: { 'subscriptions' => [], 'nextCursor' => 12 }.to_json)
    end
    let!(:later) do
      stub_request(:get, 'https://substack.com/api/v1/subscriptions/page_v2?cursor=12')
        .to_return(status: 200, body: { 'subscriptions' => [], 'nextCursor' => nil }.to_json)
    end

    it { expect(client.subscriptions_page['nextCursor']).to eq 12 }
    it { expect(client.subscriptions_page(12)['nextCursor']).to be_nil }
  end

  describe '#public_profile' do
    before do
      stub_request(:get, 'https://substack.com/api/v1/user/42-eva/public_profile')
        .to_return(status: 200, body: { 'handle' => 'eva', 'followsViewer' => true }.to_json)
      stub_request(:get, 'https://substack.com/api/v1/user/42-nope/public_profile')
        .to_return(status: 404, body: { 'error' => 'Not found' }.to_json)
    end

    it { expect(client.public_profile(42, 'eva')['followsViewer']).to be true }
    it { expect { client.public_profile(42, 'nope') }.to raise_error Substack::Client::NotFound }
  end

  describe '#public_profile_by_handle' do
    before do
      stub_request(:get, 'https://substack.com/api/v1/user/davewise/public_profile')
        .to_return(status: 200, body: { 'id' => 27371188, 'handle' => 'davewise' }.to_json)
    end

    it { expect(client.public_profile_by_handle('davewise')['id']).to eq 27371188 }
  end

  describe '#publication_author' do
    def homepage(body)
      stub_request(:get, 'https://greblksnew.substack.com/').to_return(status: 200, body: body)
    end

    it 'reads the owner from the homepage preload' do
      homepage('<script>{"about_us_author_ids":"","author_id":193407428,"x":1,' \
               '"author_name":"Greblåks New","author_handle":"greblaksnew"}</script>')
      expect(client.publication_author('greblksnew.substack.com'))
        .to eq(user_id: 193407428, name: 'Greblåks New', handle: 'greblaksnew')
    end

    it 'reads an escaped preload, unescaping the name' do
      homepage('JSON.parse("{\\"author_id\\":441411746,\\"author_name\\":\\"The O\\u0027Kay\\",' \
               '\\"author_handle\\":\\"angelca007\\"}")')
      expect(client.publication_author('greblksnew.substack.com'))
        .to eq(user_id: 441411746, name: "The O'Kay", handle: 'angelca007')
    end

    it 'is nil when the preload has no author' do
      homepage('<html>Just a moment...</html>')
      expect(client.publication_author('greblksnew.substack.com')).to be_nil
    end

    it 'raises on a failed homepage fetch' do
      stub_request(:get, 'https://greblksnew.substack.com/').to_return(status: 503)
      expect { client.publication_author('greblksnew.substack.com') }.to raise_error Substack::Client::Error
    end
  end

  describe '#handle_for' do
    before do
      stub_request(:head, 'https://substack.com/profile/42').to_return(status: 301, headers: { 'Location' => 'https://substack.com/@eva' })
      stub_request(:head, 'https://substack.com/profile/43').to_return(status: 404)
    end

    it { expect(client.handle_for(42)).to eq 'eva' }
    it { expect(client.handle_for(43)).to be_nil }
  end

  describe '#delete_note' do
    before { stub_request(:delete, 'https://substack.com/api/v1/comment/123').to_return(status: 200, body: '') }

    it { expect(client.delete_note(123)).to eq({}) }
  end

  describe '#unsubscribe' do
    it 'DELETEs /api/v1/free on the publication’s subdomain with its publication_id' do
      stub = stub_request(:delete, 'https://evawrites.substack.com/api/v1/free')
        .with(body: { publication_id: 7001 }.to_json).to_return(status: 200, body: '')
      client.unsubscribe('evawrites', 7001)
      expect(stub).to have_been_requested
    end

    it 'refuses anything that is not a bare subdomain' do
      expect { client.unsubscribe('evil.com/x?', 7001) }.to raise_error(ArgumentError)
    end
  end

  describe '#subscribe' do
    it 'POSTs the publication id to the bulk signup' do
      stub = stub_request(:post, 'https://substack.com/api/v1/bulk_signup')
        .with(body: { publications: [7001], source: 'reader2-inbox' }.to_json).to_return(status: 200, body: '{}')
      client.subscribe(7001)
      expect(stub).to have_been_requested
    end
  end

  describe '#activity_page' do
    it 'reads the newest notifications' do
      stub_request(:get, 'https://substack.com/api/v1/activity-feed-web?filter=all').to_return(status: 200, body: { more: false }.to_json)
      expect(client.activity_page).to eq('more' => false)
    end

    it 'reads on from a given time' do
      stub_request(:get, 'https://substack.com/api/v1/activity-feed-web?filter=all&after=2026-12-29T03:02:33.069Z')
        .to_return(status: 200, body: { more: true }.to_json)
      expect(client.activity_page(Time.iso8601('2026-12-29T03:02:33.069Z'))).to eq('more' => true)
    end
  end

  describe '#publication_subscription' do
    before do
      stub_request(:get, 'https://evawrites.substack.com/api/v1/subscription')
        .to_return(status: 200, body: { is_subscribed: false }.to_json)
    end

    it { expect(client.publication_subscription('evawrites')).to eq('is_subscribed' => false) }
  end

  describe 'engagement reads' do
    subject(:client) { described_class.new(session_cookie: cookie, publication_host: 'pub.substack.com') }

    def stub_json(url, body)
      stub_request(:get, url).to_return(status: 200, body: body.to_json)
    end

    it 'pages the archive by cursor, 12 at a time' do
      stub_json('https://pub.substack.com/api/v1/archive?sort=new&limit=12', 'posts' => [], 'nextCursor' => 'a b')
      stub_json('https://pub.substack.com/api/v1/archive?sort=new&limit=12&cursor=a+b', 'posts' => [{ 'id' => 1 }])
      expect(client.archive_page['nextCursor']).to eq 'a b'
      expect(client.archive_page('a b')['posts']).to eq [{ 'id' => 1 }]
    end

    it "reads another publication's most popular posts" do
      stub_json('https://eva.substack.com/api/v1/archive?sort=top&limit=12', 'posts' => [{ 'id' => 2 }])
      expect(client.top_posts('eva')['posts']).to eq [{ 'id' => 2 }]
    end

    it 'reads all of a post’s comments from the publication' do
      stub_json('https://pub.substack.com/api/v1/post/7/comments?all_comments=true&sort=oldest_first', 'comments' => [])
      expect(client.post_comments(7)).to eq('comments' => [])
    end

    it 'reads likers and restackers of posts and Notes' do
      stub_json('https://substack.com/api/v1/post/7/reactors', [{ 'id' => 1 }])
      stub_json('https://substack.com/api/v1/post/7/restackers', [{ 'id' => 2 }])
      stub_json('https://substack.com/api/v1/comment/8/reactors', [{ 'id' => 3 }])
      stub_json('https://substack.com/api/v1/comment/8/restackers', [{ 'id' => 4 }])
      expect([client.post_reactors(7), client.post_restackers(7), client.note_reactors(8), client.note_restackers(8)].flatten.map { |r| r['id'] }).to eq [1, 2, 3, 4]
    end

    it 'pages Note replies and profile feeds by cursor' do
      stub_json('https://substack.com/api/v1/reader/comment/8/replies', 'commentBranches' => [])
      stub_json('https://substack.com/api/v1/reader/comment/8/replies?cursor=x', 'commentBranches' => [1])
      stub_json('https://substack.com/api/v1/reader/feed/profile/9', 'items' => [])
      stub_json('https://substack.com/api/v1/reader/feed/profile/9?cursor=y', 'items' => [1])
      expect(client.note_replies(8)).to eq('commentBranches' => [])
      expect(client.note_replies(8, 'x')).to eq('commentBranches' => [1])
      expect(client.profile_feed(9)).to eq('items' => [])
      expect(client.profile_feed(9, 'y')).to eq('items' => [1])
    end

    it 'refuses non-numeric ids' do
      expect { client.profile_feed('9/../x') }.to raise_error(ArgumentError)
    end
  end

  describe 'drafts' do
    subject(:client) { described_class.new(session_cookie: cookie, publication_host: host) }

    let(:host) { 'pub.substack.com' }
    let(:doc) { { 'type' => 'doc', 'content' => [] } }
    let(:bylines) { [{ id: 42, is_guest: false }] }

    describe '#create_draft' do
      let!(:stub) do
        stub_request(:post, 'https://pub.substack.com/api/v1/drafts')
          .with(headers: { 'Cookie' => 'substack.sid=sess-abc' },
                body: hash_including('draft_title' => 'Hi', 'draft_body' => doc.to_json,
                                     'type' => 'newsletter', 'audience' => 'everyone'))
          .to_return(status: 200, body: { 'id' => 7 }.to_json)
      end

      it { expect(client.create_draft(title: 'Hi', subtitle: 'yo', body_doc: doc, bylines: bylines)).to eq({ 'id' => 7 }) }

      it 'serialises the body doc and posts to the publication host' do
        client.create_draft(title: 'Hi', subtitle: 'yo', body_doc: doc, bylines: bylines)
        expect(stub).to have_been_requested
      end
    end

    describe '#update_draft' do
      let!(:stub) do
        stub_request(:put, 'https://pub.substack.com/api/v1/drafts/7')
          .with(body: hash_including('draft_title' => 'Edited'))
          .to_return(status: 200, body: { 'id' => 7 }.to_json)
      end

      it 'PUTs the changed attributes' do
        client.update_draft(7, draft_title: 'Edited')
        expect(stub).to have_been_requested
      end
    end

    describe '#get_draft' do
      before { stub_request(:get, 'https://pub.substack.com/api/v1/drafts/7').to_return(status: 200, body: { 'id' => 7 }.to_json) }

      it { expect(client.get_draft(7)).to eq({ 'id' => 7 }) }
    end

    describe '#delete_draft' do
      before { stub_request(:delete, 'https://pub.substack.com/api/v1/drafts/7').to_return(status: 200, body: '') }

      it { expect(client.delete_draft(7)).to eq({}) }
    end

    describe '#publish_draft' do
      let!(:stub) do
        stub_request(:post, 'https://pub.substack.com/api/v1/drafts/7/publish')
          .with(body: hash_including('send_email' => false))
          .to_return(status: 200, body: '{}')
      end

      it 'posts to the publish endpoint with send_email false' do
        client.publish_draft(7)
        expect(stub).to have_been_requested
      end
    end

    describe 'publication tags' do
      let(:tags_url) { 'https://pub.substack.com/api/v1/publication/post-tag' }

      it 'lists them' do
        stub_request(:get, tags_url).to_return(status: 200, body: [{ id: 'u1', name: 'sharks' }].to_json)
        expect(client.publication_tags).to eq [{ 'id' => 'u1', 'name' => 'sharks' }]
      end

      it 'creates one by name' do
        stub_request(:post, tags_url).with(body: { name: 'ligers' }.to_json).to_return(status: 200, body: { id: 'u2', name: 'ligers' }.to_json)
        expect(client.create_publication_tag('ligers')).to eq('id' => 'u2', 'name' => 'ligers')
      end

      it 'lists the ids on one post' do
        stub_request(:get, 'https://pub.substack.com/api/v1/post/42/tag').to_return(status: 200, body: [{ id: 'link', post_tag_id: 'u1' }].to_json)
        expect(client.post_tag_ids(42)).to eq ['u1']
      end
    end

    describe '#add_tag' do
      let!(:stub) { stub_request(:post, 'https://pub.substack.com/api/v1/post/42/tag/tag-uuid').to_return(status: 200, body: '{}') }

      it 'posts to the tag path (tag id in the path, empty body)' do
        client.add_tag(42, 'tag-uuid')
        expect(stub).to have_been_requested
      end
    end

    describe '#remove_tag' do
      let!(:stub) { stub_request(:delete, 'https://pub.substack.com/api/v1/post/42/tag/tag-uuid').to_return(status: 200, body: '{}') }

      it 'deletes the tag path (tag id in the path)' do
        client.remove_tag(42, 'tag-uuid')
        expect(stub).to have_been_requested
      end
    end

    describe '#upload_image' do
      before do
        stub_request(:post, 'https://pub.substack.com/api/v1/image')
          .with(body: hash_including('image' => 'data:image/png;base64,AAAA'))
          .to_return(status: 200, body: { 'url' => 'https://cdn/x.png' }.to_json)
      end

      it { expect(client.upload_image('data:image/png;base64,AAAA')).to eq 'https://cdn/x.png' }
    end

    describe '#create_nav_item' do
      let!(:stub) do
        stub_request(:post, 'https://pub.substack.com/api/v1/publication/navigation-bar-item')
          .with(body: { 'linkTitle' => 'Reviews Page 2', 'linkUrl' => 'https://pub.substack.com/p/reviews-page-2' })
          .to_return(status: 200, body: { 'id' => 'nav-uuid', 'post_id' => 222 }.to_json)
      end

      it { expect(client.create_nav_item(link_title: 'Reviews Page 2', link_url: 'https://pub.substack.com/p/reviews-page-2')).to eq({ 'id' => 'nav-uuid', 'post_id' => 222 }) }

      it 'posts linkTitle and linkUrl' do
        client.create_nav_item(link_title: 'Reviews Page 2', link_url: 'https://pub.substack.com/p/reviews-page-2')
        expect(stub).to have_been_requested
      end

      it 'posts the group to put it in' do
        in_group = stub_request(:post, 'https://pub.substack.com/api/v1/publication/navigation-bar-item')
                   .with(body: { 'linkTitle' => '2', 'linkUrl' => 'https://pub.substack.com/p/x', 'parentId' => 'group-1' })
                   .to_return(status: 200, body: '{}')
        client.create_nav_item(link_title: '2', link_url: 'https://pub.substack.com/p/x', parent_id: 'group-1')
        expect(in_group).to have_been_requested
      end
    end

    describe '#create_nav_group' do
      before do
        stub_request(:post, 'https://pub.substack.com/api/v1/publication/navigation-bar-item/group')
          .with(body: { 'title' => 'Reviews' }).to_return(status: 200, body: { 'id' => 'group-1' }.to_json)
      end

      it { expect(client.create_nav_group(title: 'Reviews')).to eq({ 'id' => 'group-1' }) }
    end

    describe '#update_nav_item' do
      let!(:stub) do
        stub_request(:put, 'https://pub.substack.com/api/v1/publication/navigation-bar-item/nav-1')
          .with(body: { 'linkTitle' => '...3', 'linkUrl' => 'https://pub.substack.com/p/x' }).to_return(status: 200, body: '{}')
      end

      it 'PUTs the title and link' do
        client.update_nav_item('nav-1', link_title: '...3', link_url: 'https://pub.substack.com/p/x')
        expect(stub).to have_been_requested
      end
    end

    describe '#move_nav_item_to_group' do
      let!(:stub) do
        stub_request(:put, 'https://pub.substack.com/api/v1/publication/navigation-bar-item/nav-1/move-to-group')
          .with(body: { 'groupId' => 'group-1' }).to_return(status: 200, body: '{}')
      end

      it 'PUTs the group id' do
        client.move_nav_item_to_group('nav-1', 'group-1')
        expect(stub).to have_been_requested
      end
    end

    describe '#navigation_bar_items' do
      let(:items) do
        [{ 'id' => 'a', 'post_id' => 111, 'link_title' => 'Reviews Page 1' },
         { 'id' => 'b', 'post_id' => 222, 'link_title' => 'Reviews Page 2' }]
      end
      # Mirror how Substack embeds the array — an escaped JSON string in the preload.
      let(:html) { %(<html><script>var x={\\"navigationBarItems\\":#{items.to_json.gsub('"') { '\\"' }}};</script></html>) }

      before { stub_request(:get, 'https://pub.substack.com/publish/settings').to_return(status: 200, body: html) }

      it 'parses the nav items out of the homepage preload' do
        expect(client.navigation_bar_items.map { |i| i['post_id'] }).to eq [111, 222]
      end

      it 'parses them unescaped too, quotes in titles and all' do
        items.first['link_title'] = 'The "Reviews"'
        stub_request(:get, 'https://pub.substack.com/publish/settings')
          .to_return(status: 200, body: %(<script type="application/json">{"navigationBarItems":#{items.to_json}}</script>))
        expect(client.navigation_bar_items).to eq items
      end

      it 'reads as the signed-in author, since the public homepage is cached' do
        client.navigation_bar_items
        expect(WebMock).to have_requested(:get, 'https://pub.substack.com/publish/settings')
          .with(headers: { 'Cookie' => /\Asubstack\.sid=.+/ })
      end

      it 'raises when the session has lapsed' do
        stub_request(:get, 'https://pub.substack.com/publish/settings').to_return(status: 302, headers: { 'Location' => 'https://substack.com/sign-in' })
        expect { client.navigation_bar_items }.to raise_error(Substack::Client::Error, /302/)
      end

      it 'raises when the page has no nav block (e.g. a Cloudflare interstitial)' do
        stub_request(:get, 'https://pub.substack.com/publish/settings').to_return(status: 200, body: '<html>just a challenge page</html>')
        expect { client.navigation_bar_items }.to raise_error(Substack::Client::Error, /not found/)
      end
    end

    describe '#delete_nav_item' do
      let!(:stub) { stub_request(:delete, 'https://pub.substack.com/api/v1/publication/navigation-bar-item/nav-1').to_return(status: 200, body: '{}') }

      it 'deletes the item by id' do
        client.delete_nav_item('nav-1')
        expect(stub).to have_been_requested
      end
    end

    describe '#reorder_nav_items' do
      let!(:stub) do
        stub_request(:put, 'https://pub.substack.com/api/v1/publication/navigation-bar-item/siblingRank')
          .with(body: { 'siblingRank' => %w[a b c] })
          .to_return(status: 200, body: '{}')
      end

      it 'PUTs the ordered id list' do
        client.reorder_nav_items(%w[a b c])
        expect(stub).to have_been_requested
      end
    end

    context 'without a publication host' do
      let(:host) { nil }
      it { expect { client.get_draft(7) }.to raise_error(Substack::Client::Error, /publication host/) }
    end
  end

  describe 'rate limiting' do
    before { allow(client).to receive(:backoff_sleep) }

    context 'retries after a 429 then succeeds' do
      before do
        stub_request(:get, 'https://substack.com/api/v1/reader/comment/1')
          .to_return({ status: 429, headers: { 'Retry-After' => '0' } }, { status: 200, body: { 'ok' => true }.to_json })
      end

      it { expect(client.get_note(1)).to eq({ 'ok' => true }) }
      it 'backs off before retrying' do
        client.get_note(1)
        expect(client).to have_received(:backoff_sleep)
      end
    end

    context 'retries a transient 502 then succeeds' do
      before do
        stub_request(:get, 'https://substack.com/api/v1/reader/comment/1')
          .to_return({ status: 502, body: '<html>' }, { status: 200, body: { 'ok' => true }.to_json })
      end

      it { expect(client.get_note(1)).to eq({ 'ok' => true }) }
    end

    context 'gives up after MAX_RETRIES of persistent 429' do
      before { stub_request(:get, %r{substack\.com}).to_return(status: 429, body: 'Too Many Requests') }
      it { expect { client.get_note(1) }.to raise_error(Substack::Client::Error, /429/) }
    end

    describe '.without_waiting' do
      before { stub_request(:get, %r{substack\.com}).to_return(status: 429) }

      it 'raises Busy' do
        expect { described_class.without_waiting { client.get_note(1) } }.to raise_error(Substack::Client::Busy, /busy/)
      end

      it 'does not wait' do
        described_class.without_waiting { client.get_note(1) } rescue nil
        expect(client).to_not have_received(:backoff_sleep)
      end

      it 'asks Substack only once' do
        described_class.without_waiting { client.get_note(1) } rescue nil
        expect(WebMock).to have_requested(:get, %r{substack\.com}).once
      end

      it 'waits again afterwards' do
        described_class.without_waiting { nil }
        client.get_note(1) rescue nil
        expect(client).to have_received(:backoff_sleep).at_least(:once)
      end
    end
  end

  describe 'session-health recording' do
    context 'a rejected cookie' do
      before do
        stub_request(:get, %r{substack\.com}).to_return(status: 403, body: 'nope')
        begin; client.get_note(1); rescue Substack::Client::AuthError; end
      end

      it { expect(SubstackSyncConfig.instance.reload.session_healthy?).to be false }
    end

    context 'a successful call after an outage' do
      before do
        SubstackSyncConfig.instance.update_columns(session_healthy: false, session_error: 'was dead')
        stub_request(:get, 'https://substack.com/api/v1/reader/comment/1').to_return(status: 200, body: '{}')
        client.get_note(1)
      end

      it { expect(SubstackSyncConfig.instance.reload.session_healthy?).to be true }
    end

    context 'a refusal after the cookie already worked on this client' do
      before do
        SubstackSyncConfig.instance.update_columns(session_healthy: true)
        stub_request(:get, 'https://substack.com/api/v1/reader/comment/1').to_return(status: 200, body: '{}')
        stub_request(:get, 'https://substack.com/api/v1/reader/comment/2').to_return(status: 403, body: 'nope')
        client.get_note(1)
      end

      it 'says the cookie is likely fine' do
        expect { client.get_note(2) }.to raise_error(Substack::Client::AuthError, /likely not the cookie/)
      end

      it 'leaves the session marked healthy' do
        begin; client.get_note(2); rescue Substack::Client::AuthError; end
        expect(SubstackSyncConfig.instance.reload.session_healthy?).to be true
      end
    end
  end

  describe '#verify_session' do
    context 'with no reviews draft configured' do
      before { stub_request(:get, 'https://substack.com/api/v1/subscriptions?tvOnly=false').to_return(status: 200, body: '{}') }

      it { expect(client.verify_session).to be true }
    end

    context 'with a reviews draft configured' do
      subject(:client) { described_class.new(session_cookie: cookie, publication_host: 'pub.substack.com') }

      before do
        SubstackSyncConfig.instance.update!(reviews_draft_id: 555)
        stub_request(:get, 'https://pub.substack.com/api/v1/drafts/555').to_return(status: 200, body: '{}')
        client.verify_session
      end

      it { expect(a_request(:get, 'https://pub.substack.com/api/v1/drafts/555')).to have_been_made }
    end

    context 'when the cookie is rejected' do
      before { stub_request(:get, %r{substack\.com}).to_return(status: 401, body: 'no') }

      it { expect { client.verify_session }.to raise_error(Substack::Client::AuthError) }
    end
  end

  describe 'connection timeouts' do
    before { stub_request(:get, 'https://substack.com/api/v1/reader/comment/1').to_return(status: 200, body: '{}') }

    it 'applies open and read timeouts to the connection' do
      captured = nil
      allow(Net::HTTP).to receive(:start).and_wrap_original do |orig, *args, **kwargs, &blk|
        captured = kwargs
        orig.call(*args, **kwargs, &blk)
      end
      client.get_note(1)
      expect(captured).to include(open_timeout: 10, read_timeout: 30)
    end
  end

  describe 'error handling' do
    context 'auth failure' do
      before { stub_request(:get, %r{substack\.com}).to_return(status: 403, body: 'nope') }
      it { expect { client.get_note(1) }.to raise_error(Substack::Client::AuthError) }
      it { expect { client.get_note(1) }.to raise_error(Substack::Client::AuthError, %r{GET /api/v1/reader/comment/1 → 403: nope}) }
    end

    context 'a refusal that wants a fresh 2FA sign-in' do
      subject(:client) { described_class.new(session_cookie: cookie, publication_host: 'pub.substack.com') }

      before do
        SubstackSyncConfig.instance.update_columns(session_healthy: true)
        stub_request(:post, %r{substack\.com}).to_return(
          status: 403, body: '{"error":"For your security, please sign out and sign back in to do this.","type":"reauthentication_required"}'
        )
      end

      it { expect { client.publish_draft(7) }.to raise_error(Substack::Client::ReauthRequired, /fresh 2FA sign-in/) }

      it 'leaves the session marked healthy' do
        begin; client.publish_draft(7); rescue Substack::Client::ReauthRequired; end
        expect(SubstackSyncConfig.instance.reload.session_healthy?).to be true
      end
    end

    context 'auth failure with an HTML body' do
      before do
        stub_request(:get, %r{substack\.com}).to_return(
          status: 403, headers: { 'cf-mitigated' => 'challenge' },
          body: '<html><head><style>p{}</style></head><body><p>Just a moment...</p></body></html>'
        )
      end

      it { expect { client.get_note(1) }.to raise_error(Substack::Client::AuthError, /403 \(Cloudflare\): Just a moment\.\.\./) }
    end

    context 'other failure' do
      before { stub_request(:get, %r{substack\.com}).to_return(status: 500, body: 'boom') }
      it { expect { client.get_note(1) }.to raise_error(Substack::Client::Error, /500/) }
    end

    context 'missing cookie' do
      let(:cookie) { nil }
      it { expect { client.get_note(1) }.to raise_error(Substack::Client::AuthError, /No Substack session/) }
    end

    context 'a field-validation rejection' do
      before do
        stub_request(:get, %r{substack\.com})
          .to_return(status: 400, body: { 'errors' => [{ 'location' => 'body', 'param' => 'draft_subtitle', 'value' => 'x' }] }.to_json)
      end

      it 'exposes the rejected param' do
        error = begin
          client.get_note(1)
        rescue Substack::Client::Error => e
          e
        end
        expect(error.param).to eq 'draft_subtitle'
      end
    end

    context 'a body that is not parseable JSON' do
      before { stub_request(:get, %r{substack\.com}).to_return(status: 400, body: 'not json') }

      it 'leaves param nil rather than raising on top of the original error' do
        error = begin
          client.get_note(1)
        rescue Substack::Client::Error => e
          e
        end
        expect(error.param).to be_nil
      end
    end
  end

  describe '.retrying_subtitle_rejection' do
    def subtitle_error
      Substack::Client::Error.new('Substack API 400: nope', param: 'draft_subtitle')
    end

    it 'returns the block result on success' do
      expect(described_class.retrying_subtitle_rejection { 'ok' }).to eq 'ok'
    end

    it 'retries after a draft_subtitle rejection and returns the eventual success' do
      attempts = 0
      result = described_class.retrying_subtitle_rejection do
        attempts += 1
        raise subtitle_error if attempts < 3

        'ok'
      end
      expect(result).to eq 'ok'
      expect(attempts).to eq 3
    end

    it 'gives up after max_attempts and raises the last rejection' do
      attempts = 0
      expect do
        described_class.retrying_subtitle_rejection(max_attempts: 2) do
          attempts += 1
          raise subtitle_error
        end
      end.to raise_error(Substack::Client::Error)
      expect(attempts).to eq 2
    end

    it 'does not retry a rejection of a different param' do
      attempts = 0
      other_error = Substack::Client::Error.new('Substack API 400: nope', param: 'draft_title')
      expect do
        described_class.retrying_subtitle_rejection do
          attempts += 1
          raise other_error
        end
      end.to raise_error(Substack::Client::Error)
      expect(attempts).to eq 1
    end
  end

  describe '#sections' do
    subject(:client) { described_class.new(session_cookie: cookie, publication_host: 'pub.substack.com') }

    def homepage(preloads)
      "<html><head><script type=\"application/json\" id=\"preloads-json\">#{preloads.to_json}</script></head></html>"
    end

    it "lists the Sections from the homepage's preloads" do
      stub_request(:get, 'https://pub.substack.com/')
        .to_return(status: 200, body: homepage('pub' => { 'sections' => [{ 'id' => 77, 'name' => 'BS' }] }))
      expect(client.sections).to eq [{ 'id' => 77, 'name' => 'BS' }]
    end

    it 'is empty when the publication has no Sections' do
      stub_request(:get, 'https://pub.substack.com/').to_return(status: 200, body: homepage('pub' => {}))
      expect(client.sections).to eq []
    end

    it 'raises when the homepage has no preloads (blocked)' do
      stub_request(:get, 'https://pub.substack.com/').to_return(status: 200, body: '<html>Just a moment…</html>')
      expect { client.sections }.to raise_error(Substack::Client::Error, /preloads not found/)
    end

    it 'raises when the preloads are not JSON' do
      stub_request(:get, 'https://pub.substack.com/')
        .to_return(status: 200, body: '<script type="application/json" id="preloads-json">{nope</script>')
      expect { client.sections }.to raise_error(Substack::Client::Error, /unparseable/)
    end
  end
end
