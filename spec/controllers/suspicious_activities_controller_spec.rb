require 'rails_helper'

describe SuspiciousActivitiesController, type: :controller do
  render_views
  let(:member) { create(:user) }
  let(:admin) { create(:user, admin: true) }
  let!(:activity) do
    SuspiciousActivity.create!(user: member, reason: 'surgeon_rate', window_started_at: Time.current,
      observed_count: 41, threshold: 40, period_seconds: 60, user_agent: '<script>alert(1)</script>', request_target: 'surgeons#show')
  end

  it 'rejects non-admins from viewing or reviewing account evidence' do
    sign_in(member)
    get :index, params: { locale: 'en' }
    expect(response.status).to eq(403)
    patch :update, params: { locale: 'en', id: activity.id }
    expect(response.status).to eq(403)
    expect(activity.reload.reviewed_at).to be_nil
  end

  it 'redirects anonymous visitors to sign in' do
    sign_in(nil)
    get :index, params: { locale: 'en' }
    expect(response).to redirect_to(new_user_session_path(locale: 'en'))
  end

  it 'shows admins the account and evidence with escaped headers and no-store caching' do
    sign_in(admin)
    get :index, params: { locale: 'en' }
    expect(response.status).to eq(200)
    expect(response.body).to include(member.username, '41 requests', 'not confirmed scrapers')
    expect(response.body).not_to include('<script>alert(1)</script>')
    expect(response.headers['Cache-Control']).to include('no-store')
  end

  it 'records who reviewed evidence without changing the account privileges' do
    sign_in(admin)
    patch :update, params: { locale: 'en', id: activity.id, user_id: admin.id, admin: true }
    expect(activity.reload.reviewed_by_id).to eq(admin.id)
    expect(activity.reviewed_at).to be_present
    expect(member.reload.admin?).to eq(false)
    get :index, params: { locale: 'en' }
    expect(assigns(:activities)).to be_empty
    get :index, params: { locale: 'en', reviewed: '1' }
    expect(assigns(:activities)).to include(activity)
  end

  it 'shows the latest evidence per account and reason instead of repeated rows' do
    newer = activity.dup
    newer.created_at = 1.minute.from_now
    newer.window_started_at = 1.minute.from_now
    newer.save!
    sign_in(admin)
    get :index, params: { locale: 'en' }
    expect(assigns(:activities).to_a).to eq([newer])
    patch :update, params: { locale: 'en', id: newer.id }
    expect(activity.reload.reviewed_by_id).to eq(admin.id)
    expect(newer.reload.reviewed_by_id).to eq(admin.id)
  end

  it 'preserves the original reviewer if an admin submits a stale page' do
    first = create(:user, admin: true)
    activity.update!(reviewed_at: 1.hour.ago, reviewed_by: first)
    sign_in(admin)
    patch :update, params: { locale: 'en', id: activity.id }
    expect(activity.reload.reviewed_by_id).to eq(first.id)
  end

  it 'allows review after the account has been deleted' do
    member.delete
    sign_in(admin)
    get :index, params: { locale: 'en' }
    expect(response.body).to include('Deleted account')
    patch :update, params: { locale: 'en', id: activity.id }
    expect(activity.reload.reviewed_by_id).to eq(admin.id)
  end

  it 'keeps evidence that arrived after the displayed flag unreviewed' do
    later = activity.dup
    later.created_at = 1.minute.from_now
    later.window_started_at = 1.minute.from_now
    later.save!
    sign_in(admin)
    patch :update, params: { locale: 'en', id: activity.id }
    expect(activity.reload.reviewed_at).to be_present
    expect(later.reload.reviewed_at).to be_nil
  end

  it 'renders legacy accounts with a missing username' do
    member.update_column(:username, nil)
    sign_in(admin)
    get :index, params: { locale: 'en' }
    expect(response.status).to eq(200)
    expect(response.body).to include('Unnamed account')
  end
end
