class CreateChatExchanges < ActiveRecord::Migration[8.1]
  def change
    create_table :chat_exchanges do |t|
      t.references :account, null: false, foreign_key: true
      t.references :session, null: false, foreign_key: true
      t.text :question, null: false
      t.text :answer
      t.string :status, null: false, default: "queued"
      t.string :error_message
      # Which tools Claude used and with what arguments, never what they returned.
      t.jsonb :tool_calls, null: false, default: []
      t.string :model

      t.timestamps
    end

    add_index :chat_exchanges, %i[session_id account_id id]
    # One question at a time per conversation, even if two requests arrive together.
    add_index :chat_exchanges, %i[session_id account_id], unique: true, where: "status IN ('queued', 'processing')",
              name: "index_chat_exchanges_on_one_in_flight"
  end
end
