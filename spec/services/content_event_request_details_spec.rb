require 'rails_helper'

describe ContentEventRequestDetails do
  def request_with(headers = {})
    ActionDispatch::TestRequest.create({ 'REMOTE_ADDR' => '203.0.113.8' }.merge(headers))
  end

  it 'keeps the user agent, language and where the visitor came from' do
    request = request_with('HTTP_USER_AGENT' => 'Mozilla/5.0 (X11; Linux) HeadlessChrome/145', 'HTTP_ACCEPT_LANGUAGE' => 'de-DE,de;q=0.9', 'HTTP_REFERER' => 'https://www.google.com/search?q=dr+someone&x=1')

    expect(described_class.for(request, anonymous: true)).to include(
      user_agent: 'Mozilla/5.0 (X11; Linux) HeadlessChrome/145', accept_language: 'de-DE,de;q=0.9', referrer_host: 'www.google.com'
    )
  end

  it 'keeps only the host of the referrer, never the path or query' do
    details = described_class.for(request_with('HTTP_REFERER' => 'https://example.com/private/path?token=abc'), anonymous: true)

    expect(details.values.join).not_to include('token')
    expect(details[:referrer_host]).to eq('example.com')
  end

  it 'leaves out what is missing or unusable' do
    details = described_class.for(request_with('HTTP_REFERER' => 'not a url at all'), anonymous: false)

    expect(details).to include(accept_language: nil, referrer_host: nil)
    expect(details).not_to have_key(:ip_address)
  end

  it 'shortens long headers and drops invalid bytes and NULs, which would break the insert' do
    request = request_with('HTTP_USER_AGENT' => "bot\xFF\u0000#{'a' * 500}".b, 'HTTP_ACCEPT_LANGUAGE' => 'x' * 500)

    details = described_class.for(request, anonymous: true)

    expect(details[:user_agent].length).to eq(300)
    expect(details[:user_agent]).to start_with('bot').and satisfy { |agent| agent.valid_encoding? && !agent.include?("\u0000") }
    expect(details[:accept_language].length).to eq(100)
  end

  it 'stores the IP address only for anonymous visitors' do
    request = request_with

    expect(described_class.for(request, anonymous: true)[:ip_address]).to eq('203.0.113.8')
    expect(described_class.for(request, anonymous: false)).not_to have_key(:ip_address)
  end

  it 'stores no IP address when the encryption keys are not configured' do
    allow(ContentEvent).to receive(:ip_address_storable?).and_return(false)

    expect(described_class.for(request_with, anonymous: true)).not_to have_key(:ip_address)
  end

  it 'requires explicit address collection opt-in even when keys exist' do
    original = Rails.configuration.x.content_event_store_ips
    Rails.configuration.x.content_event_store_ips = false
    expect(described_class.for(request_with, anonymous: true)).not_to have_key(:ip_address)
  ensure
    Rails.configuration.x.content_event_store_ips = original
  end

  it 'still records request details with opt-in on but encryption keys missing' do
    keys = ActiveRecord::Encryption::Config.new
    allow(ActiveRecord::Encryption).to receive(:config).and_return(keys)
    expect(ContentEvent.ip_address_storable?).to be_falsey
    expect(described_class.for(request_with, anonymous: true)).not_to have_key(:ip_address)
  end

  it 'copes with a request that offers none of this (a bare double)' do
    expect(described_class.for(double(remote_ip: '203.0.113.8'), anonymous: true)).to include(ip_address: '203.0.113.8', user_agent: nil)
  end
end
