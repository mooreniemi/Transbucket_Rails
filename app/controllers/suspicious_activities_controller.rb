class SuspiciousActivitiesController < ApplicationController
  before_action :authenticate_user!
  before_action :require_admin!
  before_action :prevent_caching

  def index
    @reviewed = params[:reviewed] == '1'
    scope = SuspiciousActivity.where('created_at >= ?', 30.days.ago)
    scope = @reviewed ? scope.where.not(reviewed_at: nil) : scope.where(reviewed_at: nil)
    latest_ids = scope.select('DISTINCT ON (user_id, reason) id').order(:user_id, :reason, created_at: :desc, id: :desc)
    @activities = SuspiciousActivity.where(id: latest_ids).includes(:user, :reviewed_by).order(created_at: :desc).limit(100)
  end

  def update
    activity = SuspiciousActivity.find(params[:id])
    # Review the displayed account/reason group without overwriting an earlier
    # review from another admin or reviewing evidence that arrived afterwards.
    SuspiciousActivity.where(user_id: activity.user_id, reason: activity.reason, reviewed_at: nil).
      where('created_at <= ?', activity.created_at).
      update_all(reviewed_at: Time.current, reviewed_by_id: current_user.id, updated_at: Time.current)
    redirect_to suspicious_activities_path, notice: 'Activity marked reviewed. No account permissions changed.'
  end

  private

  def require_admin!
    head :forbidden unless current_user.admin?
  end

  def prevent_caching
    response.headers['Cache-Control'] = 'no-store'
  end
end
