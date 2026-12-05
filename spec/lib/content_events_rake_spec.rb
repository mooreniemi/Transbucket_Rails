require 'rails_helper'
require 'rake'

describe 'content_events rake tasks' do
  before(:all) do
    Rails.application.load_tasks unless Rake::Task.task_defined?('content_events:traffic_report')
  end

  let(:procedure) { create(:procedure) }

  def event(attributes = {})
    ContentEvent.create!({
      content_type: 'Procedure', content_id: procedure.id, event_type: 'view', source: 'client',
      visitor_hash: SecureRandom.hex(32), network_hash: SecureRandom.hex(32), occurred_at: 1.hour.ago
    }.merge(attributes))
  end

  def run_task(name, *args)
    Rake::Task[name].reenable
    capture = StringIO.new
    original = $stdout
    $stdout = capture
    Rake::Task[name].invoke(*args)
    capture.string
  ensure
    $stdout = original
  end

  it 'reports which user agents and addresses are busiest among anonymous visitors' do
    3.times { event(user_agent: 'ScraperBot/2.0', ip_address: '203.0.113.8', client_context: { 'webdriver' => 'yes' }) }
    event(user_agent: 'Mozilla/5.0 (iPhone)', ip_address: '198.51.100.4')
    event(user_id: create(:user).id, visitor_hash: nil, network_hash: nil, user_agent: 'MemberBrowser')

    output = run_task('content_events:traffic_report', '7')

    expect(output).to match(/ScraperBot\/2\.0/)
    expect(output).to match(/3\s+3\s+100%\s+ScraperBot/)
    expect(output).to match(/3\s+1\s+203\.0\.113\.8/)
    expect(output).not_to include('MemberBrowser')
  end

  it 'shows what one address did' do
    event(user_agent: 'ScraperBot/2.0', ip_address: '203.0.113.8')
    event(user_agent: 'Other', ip_address: '198.51.100.4')

    output = run_task('content_events:lookup_ip', '203.0.113.8')

    expect(output).to include('1 events from 203.0.113.8')
    expect(output).to include('ScraperBot/2.0')
    expect(output).not_to include('Other')
  end

  it 'forgets old addresses and keeps recent ones, leaving the rest of the event alone' do
    old = event(ip_address: '203.0.113.8', user_agent: 'ScraperBot/2.0', occurred_at: 40.days.ago)
    recent = event(ip_address: '203.0.113.9')

    expect(run_task('content_events:purge_ip_addresses', '30')).to include('Cleared 1 ')

    expect(old.reload).to have_attributes(ip_address: nil, user_agent: 'ScraperBot/2.0')
    expect(recent.reload.ip_address).to eq('203.0.113.9')
  end

  it 'expires request metadata and old review flags while preserving activity events' do
    old = event(user_agent: 'Crawler', accept_language: 'en', referrer_host: 'example.org', occurred_at: 40.days.ago)
    recent = event(user_agent: 'RecentBrowser')
    user = create(:user)
    old_flag = SuspiciousActivity.create!(user: user, reason: 'automation_signal', window_started_at: 100.days.ago,
      observed_count: 1, threshold: 0, period_seconds: 86_400, created_at: 100.days.ago)
    expect(run_task('content_events:prune_observation_data')).to include('content events preserved')
    expect(old.reload).to have_attributes(user_agent: nil, accept_language: nil, referrer_host: nil)
    expect(recent.reload.user_agent).to eq('RecentBrowser')
    expect(SuspiciousActivity.exists?(old_flag.id)).to eq(false)
  end
end
