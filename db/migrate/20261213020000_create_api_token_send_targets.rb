class CreateApiTokenSendTargets < ActiveRecord::Migration[8.1]
  def change
    create_table :api_token_send_targets do |t|
      t.references :api_token, null: false, foreign_key: { on_delete: :cascade }
      t.references :channel, foreign_key: { on_delete: :cascade }
      t.references :conversation, foreign_key: { on_delete: :cascade }
      t.timestamps
      t.index [ :api_token_id, :channel_id ], unique: true
      t.index [ :api_token_id, :conversation_id ], unique: true
      t.check_constraint "(channel_id IS NULL) <> (conversation_id IS NULL)", name: "api_token_send_targets_one_chat"
    end
  end
end
