class CreatePerformanceAnalyses < ActiveRecord::Migration[8.1]
  def change
    create_table :performance_analyses do |t|
      t.references :account, null: false, foreign_key: true
      t.string :status, null: false, default: "queued"
      # What Claude received, the fingerprint of it, and the filter that produced it.
      t.jsonb :input, null: false
      t.string :input_digest, null: false
      t.jsonb :filter_params, null: false, default: {}
      # The validated answer, and which model wrote it.
      t.jsonb :result
      t.string :model
      t.string :error_message

      t.timestamps
    end

    # One analysis per account and fingerprint, unless it failed: a failed one can be retried.
    add_index :performance_analyses, %i[account_id input_digest], unique: true, where: "status <> 'failed'",
              name: "index_performance_analyses_on_active_digest"
    add_index :performance_analyses, %i[account_id input_digest created_at]
  end
end
