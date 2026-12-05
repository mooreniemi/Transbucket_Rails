require 'rails_helper'

describe AccountActivityObserver do
  include ActiveSupport::Testing::TimeHelpers
  let(:user) { create(:user) }
  let(:request) do
    ActionDispatch::TestRequest.create('REQUEST_METHOD' => 'GET', 'HTTP_USER_AGENT' => 'Mozilla/5.0').tap do |r|
      r.path_parameters = { controller: 'surgeons', action: 'show' }
    end
  end

  before do
    travel_to Time.utc(2026, 12, 5, 12, 0, 5)
    Rack::Attack.cache.store.clear
  end
  after { travel_back }

  it 'identifies the account only after crossing the rate threshold and avoids a row per request' do
    40.times { described_class.record(request: request, user: user) }
    expect(SuspiciousActivity.count).to eq(0)
    10.times { described_class.record(request: request, user: user) }
    expect(SuspiciousActivity.count).to eq(1)
    expect(SuspiciousActivity.last).to have_attributes(user_id: user.id, reason: 'surgeon_rate', observed_count: 41, threshold: 40, period_seconds: 60, request_target: 'surgeons#show')
  end

  it 'does not mix different accounts or time windows' do
    other = create(:user)
    30.times { described_class.record(request: request, user: user) }
    30.times { described_class.record(request: request, user: other) }
    travel 1.minute
    30.times { described_class.record(request: request, user: user) }
    expect(SuspiciousActivity.count).to eq(0)
  end

  it 'records a webdriver declaration as a reviewable hint, even on a tracking POST' do
    request.set_header('REQUEST_METHOD', 'POST')
    3.times { described_class.record(request: request, user: user, client_context: { 'webdriver' => 'yes' }) }
    expect(SuspiciousActivity.count).to eq(1)
    expect(SuspiciousActivity.last.reason).to eq('automation_signal')
  end

  it 'never attributes an anonymous request to an account' do
    described_class.record(request: request, user: nil, client_context: { 'webdriver' => 'yes' })
    expect(SuspiciousActivity.count).to eq(0)
  end

  it 'does not interrupt browsing if flag storage fails' do
    allow(SuspiciousActivity).to receive(:create!).and_raise(ActiveRecord::ConnectionTimeoutError)
    expect { described_class.record(request: request, user: user, client_context: { 'webdriver' => 'yes' }) }.not_to raise_error
  end
end
