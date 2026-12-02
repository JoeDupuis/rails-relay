class AddAutoConnectToServers < ActiveRecord::Migration[8.1]
  def change
    add_column :servers, :auto_connect, :boolean, default: false, null: false

    up_only do
      execute "UPDATE servers SET auto_connect = #{connection.quoted_true} WHERE connected_at IS NOT NULL"
    end
  end
end
