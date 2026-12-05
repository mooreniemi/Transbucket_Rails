class SuspiciousActivitiesController < ApplicationController
  before_action :authenticate_user!
  before_action :require_admin!
  before_action :prevent_caching

  def index
    @reviewed = params[:reviewed] == '1'
    scope = SuspiciousActivity.where('created_at >= ?', 30.days.ago)
    scope = @reviewed ? scope.where.not(reviewed_at: nil) : scope.where(reviewed_at: nil)
    @activities = scope.includes(:user, :reviewed_by).order(created_at: :desc).limit(100)
  end

  def update
    activity = SuspiciousActivity.find(params[:id])
    activity.update!(reviewed_at: Time.current, reviewed_by: current_user)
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
