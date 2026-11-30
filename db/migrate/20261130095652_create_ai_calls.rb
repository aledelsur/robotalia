class CreateAiCalls < ActiveRecord::Migration[8.1]
  def change
    create_table :ai_calls do |t|
      t.string :feature, null: false
      t.string :model, null: false
      t.string :status, null: false
      t.integer :input_tokens, null: false, default: 0
      t.integer :output_tokens, null: false, default: 0
      t.integer :cache_creation_input_tokens, null: false, default: 0
      t.integer :cache_read_input_tokens, null: false, default: 0
      t.decimal :cost_usd, precision: 10, scale: 6, null: false, default: 0
      t.integer :latency_ms
      t.string :error_class

      t.timestamps
    end

    add_index :ai_calls, :created_at
    add_index :ai_calls, :feature
  end
end
