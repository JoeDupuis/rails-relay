class ApiToken < ApplicationRecord
  PREFIX = "rrc_"
  MAX_TOKEN_LENGTH = 100
  LAST_USED_RESOLUTION = 1.minute

  belongs_to :user

  enum :permission, { read: "read", read_write: "read_write" }, default: :read, validate: true

  validates :name, presence: true, length: { maximum: 100 }
  validates :token_digest, presence: true, uniqueness: true

  before_validation :generate_token, on: :create

  attr_reader :plaintext_token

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
    read_write?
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
end
