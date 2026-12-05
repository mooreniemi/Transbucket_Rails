require 'rails_helper'

describe 'Account activity observation', type: :request do
  after { Warden.test_reset! }

  it 'ties server-observed automation to the signed-in account without refusing the page' do
    user = create(:user, :with_confirmation)
    surgeon = create(:surgeon)
    login_as(user, scope: :user)
    get "/en/surgeons/#{surgeon.id}", headers: { 'HTTP_USER_AGENT' => 'HeadlessChrome/145' }
    expect(response.status).to eq(200)
    expect(SuspiciousActivity.find_by(user_id: user.id, reason: 'automation_signal')).to be_present
  end
end
