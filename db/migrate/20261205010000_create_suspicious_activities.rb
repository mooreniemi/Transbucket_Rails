class CreateSuspiciousActivities < ActiveRecord::Migration[8.1]
  def change
    create_table :suspicious_activities do |t|
      t.bigint :user_id, null: false
      t.string :reason, null: false
      t.datetime :window_started_at, null: false
      t.integer :observed_count, null: false
      t.integer :threshold, null: false
      t.integer :period_seconds, null: false
      t.string :user_agent, limit: 300
      t.string :request_target, limit: 100
      t.datetime :reviewed_at
      t.bigint :reviewed_by_id
      t.timestamps
    end
    add_index :suspicious_activities, [:user_id, :reason, :window_started_at], unique: true, name: 'index_suspicious_activities_on_account_window'
    add_index :suspicious_activities, [:reviewed_at, :created_at]
  end
end
