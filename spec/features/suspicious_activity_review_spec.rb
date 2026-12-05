require 'rails_helper'

describe 'Admin activity review', js: true do
  after { Warden.test_reset! }

  it 'shows the account and evidence and records an admin review' do
    admin = create(:user, :with_confirmation, admin: true)
    member = create(:user, :with_confirmation)
    activity = SuspiciousActivity.create!(user: member, reason: 'surgeon_rate', window_started_at: Time.current,
      observed_count: 41, threshold: 40, period_seconds: 60, user_agent: 'ExampleBrowser', request_target: 'surgeons#show')
    login_as(admin, scope: :user)
    visit '/en/suspicious_activities'
    expect(page).to have_content('Possible scraping activity')
    expect(page).to have_content(member.username)
    expect(page).to have_content('41 requests')
    page.save_screenshot(ENV['SCRAPER_REVIEW_SCREENSHOT']) if ENV['SCRAPER_REVIEW_SCREENSHOT']
    click_button 'Mark reviewed', match: :first
    expect(page).to have_content('Activity marked reviewed')
    expect(activity.reload.reviewed_by_id).to eq(admin.id)
  end
end
