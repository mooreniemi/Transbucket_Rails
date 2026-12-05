require 'rails_helper'

# Rack::Attack (config/initializers/rack_attack.rb): off in specs unless a
# group switches it on, with counts reset between examples.
describe 'Rack::Attack rate limits', type: :request do
  let(:limit) { Rack::Attack::RULES.fetch('surgeon-pages')[:limit] }
  let(:surgeon) { create(:surgeon) }
  let(:path) { "/en/surgeons/#{surgeon.id}" }

  def visit_as(ip, times: 1, target: path)
    times.times.map do
      begin
        get(target, headers: { 'REMOTE_ADDR' => ip })
        response.status
      rescue ActionController::RoutingError
        404 # no such asset in specs; what matters is that Rack::Attack did not answer 429
      end
    end
  end

  before do
    Rack::Attack.enabled = true
    Rack::Attack.cache.store.clear
  end

  after do
    Rack::Attack.enabled = false
    Rack::Attack.cache.store.clear
    Rails.configuration.x.rack_attack_enforce = false
  end

  context 'when enforced' do
    before { Rails.configuration.x.rack_attack_enforce = true }

    it 'answers 429 with Retry-After once a network asks for surgeon pages faster than the limit' do
      statuses = visit_as('203.0.113.9', times: limit + 1)

      expect(statuses.first(limit)).to all(eq(200))
      expect(statuses.last).to eq(429)
      expect(response.headers['Retry-After']).to eq('60')
    end

    it 'leaves other networks alone while one is over the limit' do
      visit_as('203.0.113.9', times: limit + 1)

      expect(visit_as('203.0.113.10')).to eq([200])
    end

    it 'does not count assets' do
      statuses = visit_as('203.0.113.9', times: limit + 5, target: '/assets/does-not-exist.js')

      expect(statuses).not_to include(429)
    end

    it 'does not count the tracking beacons (they are posts)' do
      statuses = (limit + 5).times.map { post('/en/content_events', params: { content_type: 'Page', content_id: 1, event_type: 'open' }, headers: { 'REMOTE_ADDR' => '203.0.113.9' }); response.status }

      expect(statuses).not_to include(429)
    end
  end

  context 'when only watching (the default)' do
    it 'never refuses anyone, and logs the first request over the limit once' do
      allow(Rails.logger).to receive(:warn)

      statuses = visit_as('203.0.113.9', times: limit + 3)

      expect(statuses).to all(eq(200))
      expect(Rails.logger).to have_received(:warn).with(/\[rack-attack\] would throttle surgeon-pages-log network=[0-9a-f]{64}/).once
      expect(Rails.logger).not_to have_received(:warn).with(/203\.0\.113\.9/)
    end
  end

  it 'observes a declared crawler without JavaScript or blocking it, once per network and agent per minute' do
    allow(Rails.logger).to receive(:warn)
    3.times { get(path, headers: { 'REMOTE_ADDR' => '203.0.113.9', 'HTTP_USER_AGENT' => 'ExampleCrawler/1.0' }) }

    expect(response.status).to eq(200)
    expect(Rails.logger).to have_received(:warn).with(/observed automation-signal network=[0-9a-f]{64}.*ExampleCrawler/).once
    expect(Rails.logger).not_to have_received(:warn).with(/203\.0\.113\.9/)
  end

  it 'observes headless clients without calling them verified bots' do
    allow(Rails.logger).to receive(:warn)
    get(path, headers: { 'REMOTE_ADDR' => '203.0.113.9', 'HTTP_USER_AGENT' => 'Mozilla/5.0 HeadlessChrome/145' })

    expect(response.status).to eq(200)
    expect(Rails.logger).to have_received(:warn).with(/observed automation-signal.*HeadlessChrome/).once
  end

  it 'uses the Rails-resolved client address behind a proxy' do
    request = Rack::Attack::Request.new('REMOTE_ADDR' => '10.0.0.1', 'action_dispatch.remote_ip' => '203.0.113.9')
    expect(Rack::Attack.client_address(request)).to eq('203.0.113.9')
  end

  it 'sanitizes malformed user agents before testing automation patterns' do
    request = Rack::Attack::Request.new('HTTP_USER_AGENT' => "bot\xFF\x00".b)
    expect(Rack::Attack.client_agent(request)).to eq('bot')
  end

  it 'does not mistake Cubot phones for crawler declarations' do
    expect('Mozilla/5.0 (Linux; Android 12; CUBOT KingKong)').not_to match(Rack::Attack::AUTOMATION_AGENT)
    %w[Scrapy/2.0 python-urllib/3 Go-http-client/1.1 Googlebot/2.1].each do |agent|
      expect(agent).to match(Rack::Attack::AUTOMATION_AGENT)
    end
  end
end
