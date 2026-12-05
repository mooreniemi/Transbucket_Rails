require 'rails_helper'

describe ContentEventRecorder do
  let(:request) { double(remote_ip: '203.0.113.8') }

  it 'records an anonymous procedure view with one-way, non-raw identifiers' do
    procedure = create(:procedure)

    expect(described_class.record(
      request: request,
      current_user: nil,
      locale: :en,
      content_type: 'Procedure',
      content_id: procedure.id,
      event_type: 'view',
      visitor_id: 'browser-only-id'
    )).to be(true)

    event = ContentEvent.last
    expect(event).to have_attributes(content_type: 'Procedure', content_id: procedure.id, event_type: 'view', source: 'client', locale: 'en')
    expect(event.visitor_hash).to match(/\A[0-9a-f]{64}\z/)
    expect(event.network_hash).to match(/\A[0-9a-f]{64}\z/)
    expect(event.visitor_hash).not_to include('browser-only-id')
    expect(event.network_hash).not_to include('203.0.113.8')
  end

  describe 'who sent the request' do
    let(:procedure) { create(:procedure) }
    let(:full_request) do
      ActionDispatch::TestRequest.create('REMOTE_ADDR' => '203.0.113.8', 'HTTP_USER_AGENT' => 'ScraperBot/2.0', 'HTTP_ACCEPT_LANGUAGE' => 'ja', 'HTTP_REFERER' => 'https://example.org/somewhere')
    end

    def record_as(user, request)
      described_class.record(request: request, current_user: user, locale: :en, content_type: 'Procedure', content_id: procedure.id, event_type: 'view', visitor_id: 'browser-only-id')
    end

    it 'keeps the user agent, language, referrer host and an encrypted IP address for an anonymous visitor' do
      record_as(nil, full_request)

      event = ContentEvent.last
      expect(event).to have_attributes(user_agent: 'ScraperBot/2.0', accept_language: 'ja', referrer_host: 'example.org', ip_address: '203.0.113.8')
      stored = ContentEvent.connection.select_value("select ip_address from content_events where id = #{event.id}")
      expect(stored).not_to include('203.0.113.8')
      expect(ContentEvent.where(ip_address: '203.0.113.8')).to eq([event])
    end

    it 'keeps no IP address for a signed-in member' do
      record_as(create(:user), full_request)

      expect(ContentEvent.last).to have_attributes(ip_address: nil, user_agent: 'ScraperBot/2.0')
    end

    it 'still records the event when the request details cannot be stored' do
      allow(ContentEvent).to receive(:ip_address_storable?).and_return(false)

      expect(record_as(nil, full_request)).to be(true)
      expect(ContentEvent.last).to have_attributes(ip_address: nil, user_agent: 'ScraperBot/2.0')
    end
  end

  it 'records a click on a navigation target without needing a record to exist' do
    expect(described_class.record(
      request: request, current_user: nil, locale: :en,
      content_type: 'Page', content_id: TrackedTarget.id_for(:news), event_type: 'open',
      visitor_id: 'browser-only-id', event_context: { surface: 'header', target: 'news' }
    )).to be(true)

    expect(ContentEvent.last).to have_attributes(content_type: 'Page', content_id: TrackedTarget.id_for(:news), event_type: 'open')
    expect(ContentEvent.last.event_context).to eq('surface' => 'header', 'target' => 'news')
  end

  it 'rejects an unknown navigation target and any Page event that is not an open' do
    base = { request: request, current_user: nil, locale: :en, content_type: 'Page', visitor_id: 'browser-only-id' }

    expect(described_class.record(base.merge(content_id: 9_999, event_type: 'open'))).to be(false)
    expect(described_class.record(base.merge(content_id: TrackedTarget.id_for(:news), event_type: 'view'))).to be(false)
    expect(ContentEvent.count).to eq(0)
  end

  it 'records a signed-in surgeon view without anonymous identifiers' do
    surgeon = create(:surgeon)
    user = create(:user)

    expect(described_class.record(
      request: request,
      current_user: user,
      locale: :fr,
      content_type: 'Surgeon',
      content_id: surgeon.id,
      event_type: 'view',
      visitor_id: nil
    )).to be(true)

    expect(ContentEvent.last).to have_attributes(user: user, visitor_hash: nil, network_hash: nil, locale: 'fr')
  end

  it 'deduplicates a visitor viewing the same content within thirty minutes' do
    procedure = create(:procedure)
    attributes = {
      request: request, current_user: nil, locale: :en, content_type: 'Procedure',
      content_id: procedure.id, event_type: 'view', visitor_id: 'same-browser'
    }

    expect(described_class.record(attributes)).to be(true)
    expect(described_class.record(attributes)).to be(false)
    expect(ContentEvent.count).to eq(1)
  end

  describe 'ad slots' do
    let(:base) do
      { request: request, current_user: nil, locale: :en, content_type: 'Page',
        content_id: TrackedTarget.id_for('ad_slot'), visitor_id: 'browser-only-id' }
    end

    it 'records an impression with its page and status' do
      expect(described_class.record(base.merge(event_type: 'impression', event_context: { 'surface' => 'procedures_index', 'status' => 'unfilled' }))).to be(true)

      expect(ContentEvent.last).to have_attributes(content_type: 'Page', content_id: TrackedTarget.id_for('ad_slot'), event_type: 'impression', source: 'client')
      expect(ContentEvent.last.event_context).to eq('surface' => 'procedures_index', 'status' => 'unfilled')
    end

    it 'counts every render, not one per visitor per half hour' do
      attributes = base.merge(event_type: 'impression', event_context: { 'surface' => 'news', 'status' => 'filled' })

      3.times { expect(described_class.record(attributes)).to be(true) }

      expect(ContentEvent.where(content_id: TrackedTarget.id_for('ad_slot')).count).to eq(3)
    end

    it 'records a view for a filled ad' do
      expect(described_class.record(base.merge(event_type: 'view', event_context: { 'surface' => 'pins_index', 'status' => 'filled' }))).to be(true)
      expect(ContentEvent.last.event_type).to eq('view')
    end

    it 'stores only a known status, and only the page and status, whatever the client sends' do
      described_class.record(base.merge(event_type: 'impression', event_context: { 'surface' => 'news', 'status' => '<script>', 'rank' => '1', 'target' => 'x' }))

      expect(ContentEvent.last.event_context).to eq('surface' => 'news', 'status' => 'unknown')
    end

    it 'never records a click on an ad slot, and still dedupes ordinary navigation targets' do
      expect(described_class.record(base.merge(event_type: 'open'))).to be(false)

      news = base.merge(content_id: TrackedTarget.id_for('news'), event_type: 'open')
      expect(described_class.record(news)).to be(true)
      expect(described_class.record(news)).to be(false)
    end
  end

  it 'records a Pin-card impression and open only for a real Pin' do
    pin = create(:pin)
    attributes = {
      request: request, current_user: nil, locale: :en, content_type: 'Pin',
      content_id: pin.id, visitor_id: 'browser'
    }

    expect(described_class.record(attributes.merge(event_type: 'impression'))).to be(true)
    expect(described_class.record(attributes.merge(event_type: 'open'))).to be(true)
    expect(ContentEvent.pluck(:event_type)).to match_array(%w[impression open])
  end

  it 'refuses unknown records and events without writing anything' do
    expect(described_class.record(
      request: request, current_user: nil, locale: :en, content_type: 'Pin',
      content_id: 999, event_type: 'gallery_open', visitor_id: 'browser'
    )).to be(false)

    expect(ContentEvent.count).to eq(0)
  end

  it 'refuses an anonymous event without its browser-only visitor identifier' do
    procedure = create(:procedure)

    expect(described_class.record(
      request: request, current_user: nil, locale: :en, content_type: 'Procedure',
      content_id: procedure.id, event_type: 'view', visitor_id: nil
    )).to be(false)

    expect(ContentEvent.count).to eq(0)
  end

  it 'swallows a database failure so telemetry cannot escape to the request' do
    procedure = create(:procedure)
    allow(ContentEvent).to receive(:transaction).and_raise(ActiveRecord::StatementInvalid, 'database unavailable')

    expect(described_class.record(
      request: request, current_user: nil, locale: :en, content_type: 'Procedure',
      content_id: procedure.id, event_type: 'view', visitor_id: 'browser'
    )).to be(false)
  end
end
