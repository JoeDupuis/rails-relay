class User < ApplicationRecord
  has_secure_password
  has_many :sessions, dependent: :destroy
  has_many :servers, dependent: :destroy
  has_many :api_tokens, dependent: :destroy

  normalizes :email_address, with: ->(e) { e.strip.downcase }

  def remember_time_zone!(name)
    return if name.blank? || name == time_zone
    return unless TZInfo::Timezone.all_identifiers.include?(name)

    update!(time_zone: name)
  end

  def zone
    ActiveSupport::TimeZone[time_zone.to_s] || ActiveSupport::TimeZone["UTC"]
  end
end
