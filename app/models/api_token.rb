class ApiToken < ApplicationRecord
  PREFIX = "rrc_"
  MAX_TOKEN_LENGTH = 100
  LAST_USED_RESOLUTION = 1.minute

  belongs_to :user
  has_many :send_targets, class_name: "ApiTokenSendTarget", dependent: :delete_all

  enum :permission, { read: "read", read_write: "read_write" }, default: :read, validate: true

  attr_accessor :send_channel_ids, :send_conversation_ids
  attr_reader :plaintext_token

  validates :name, presence: true, length: { maximum: 100 }
  validates :token_digest, presence: true, uniqueness: true
  validate :send_targets_chosen, if: :read_write?

  before_validation :generate_token, on: :create
  before_validation :build_send_targets, on: :create

  def self.authenticate(token)
    return if token.blank? || token.length > MAX_TOKEN_LENGTH || !token.start_with?(PREFIX)

    find_by(token_digest: digest(token))&.tap(&:record_use)
  end

  def self.digest(token)
    OpenSSL::HMAC.hexdigest("SHA256", digest_key, token)
  end

  def self.digest_key
    Rails.application.key_generator.generate_key("api_token_digest", 32)
  end
  private_class_method :digest_key

  def can_send?
    read_write? && sendable_ids.values.any?(&:any?)
  end

  def can_send_to?(chat)
    return false unless read_write?

    case chat
    when Channel then sendable_ids[:channels].include?(chat.id)
    when Conversation then sendable_ids[:conversations].include?(chat.id)
    else false
    end
  end

  def record_use
    return if last_used_at && last_used_at > LAST_USED_RESOLUTION.ago
    update_column(:last_used_at, Time.current)
  end

  private

  def generate_token
    return if token_digest.present?

    @plaintext_token = "#{PREFIX}#{SecureRandom.base58(43)}"
    self.token_digest = self.class.digest(@plaintext_token)
  end

  def sendable_ids
    @sendable_ids ||= {
      channels: send_targets.where.not(channel_id: nil).pluck(:channel_id).to_set,
      conversations: send_targets.where.not(conversation_id: nil).pluck(:conversation_id).to_set
    }
  end

  def build_send_targets
    return unless read_write? && user
    return if send_targets.any?

    owned_channels.where(id: Array(send_channel_ids).compact_blank).find_each do |channel|
      send_targets.build(channel: channel)
    end
    owned_conversations.where(id: Array(send_conversation_ids).compact_blank).find_each do |conversation|
      send_targets.build(conversation: conversation)
    end
  end

  def owned_channels
    Channel.joins(:server).where(servers: { user_id: user_id })
  end

  def owned_conversations
    Conversation.joins(:server).where(servers: { user_id: user_id })
  end

  def send_targets_chosen
    errors.add(:base, "Pick at least one channel or conversation this token may send to") if send_targets.empty?
  end
end
