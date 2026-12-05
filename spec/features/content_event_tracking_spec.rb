require 'rails_helper'

RSpec.describe 'Pin-list activity tracking', js: true, fake_images: true do
  let!(:user) { create(:user, :with_confirmation) }
  let!(:pin) { create(:pin, user: user) }

  after { Warden.test_reset! }

  def wait_for_event(attributes)
    Timeout.timeout(Capybara.default_max_wait_time) do
      loop do
        return if ContentEvent.where(attributes).exists?

        sleep 0.05
      end
    end
  end

  it 'tells us when the browser is driven by automation, and keeps who it was for an anonymous visitor' do
    surgeon = pin.surgeon || create(:surgeon)
    visit "/en/surgeons/#{surgeon.id}"

    wait_for_event(content_type: 'Surgeon', content_id: surgeon.id, event_type: 'view')

    event = ContentEvent.find_by(content_type: 'Surgeon', content_id: surgeon.id, event_type: 'view')
    expect(event.user_id).to be_nil
    expect(event.client_context).to include('webdriver' => 'yes') # Selenium announces itself
    expect(event.user_agent).to include('Chrome')
    expect(event.ip_address).to eq('127.0.0.1')
  end

  it 'records a real Pin card impression, open, and detail view' do
    login_as(user, scope: :user)

    visit '/en/pins'

    impression_attributes = { user: user, content_type: 'Pin', content_id: pin.id, event_type: 'impression' }
    wait_for_event(impression_attributes)
    expect(ContentEvent.find_by(impression_attributes).event_context).to include(
        'surface' => 'pins_index', 'list_mode' => 'mixed', 'rank' => '1', 'ranking_version' => 'mixed_recent_activity_v1'
    )

    find(".item[data-pin-id='#{pin.id}'] .pin-card-image a").click

    expect(page).to have_current_path("/en/pins/#{pin.id}")
    expect(page).to have_css('.pin-page-title')
    open_attributes = { user: user, content_type: 'Pin', content_id: pin.id, event_type: 'open' }
    wait_for_event(open_attributes)
    expect(ContentEvent.find_by(open_attributes).event_context).to include(
      'surface' => 'pins_index', 'list_mode' => 'mixed', 'rank' => '1', 'ranking_version' => 'mixed_recent_activity_v1'
    )
    wait_for_event(user: user, content_type: 'Pin', content_id: pin.id, event_type: 'view')
  end
end
