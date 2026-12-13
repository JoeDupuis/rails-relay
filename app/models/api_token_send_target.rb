class ApiTokenSendTarget < ApplicationRecord
  belongs_to :api_token
  belongs_to :channel, optional: true
  belongs_to :conversation, optional: true

  validate :exactly_one_chat
  validate :chat_belongs_to_token_user

  def chat
    channel || conversation
  end

  private

  def exactly_one_chat
    errors.add(:base, "must target one chat") unless channel.present? ^ conversation.present?
  end

  def chat_belongs_to_token_user
    return unless chat && api_token
    errors.add(:base, "must target your own chat") unless chat.server.user_id == api_token.user_id
  end
end
