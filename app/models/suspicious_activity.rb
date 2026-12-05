class SuspiciousActivity < ActiveRecord::Base
  belongs_to :user, optional: true
  belongs_to :reviewed_by, class_name: 'User', optional: true

  REASONS = {
    'page_rate' => 'High page request rate',
    'surgeon_rate' => 'High surgeon-page request rate',
    'automation_signal' => 'Browser automation or crawler declaration'
  }.freeze
  validates :reason, inclusion: { in: REASONS.keys }
  validates :user_id, presence: true
end
