class CreateApiTokenSendTargets < ActiveRecord::Migration[8.1]
  def change
    create_table :api_token_send_targets do |t|
      t.references :api_token, null: false, foreign_key: { on_delete: :cascade }
      t.references :channel, foreign_key: { on_delete: :cascade }
      t.references :conversation, foreign_key: { on_delete: :cascade }
      t.timestamps
    end
  end
end
