class Message < ApplicationRecord
  belongs_to :server
  belongs_to :channel, optional: true
  has_one :notification, dependent: :destroy
  has_one_attached :file

  validates :sender, presence: true
  validates :message_type, presence: true
  validate :validate_file_size, if: -> { file.attached? }

  after_create_commit :set_content_from_file, :broadcast_message, :broadcast_sidebar_update, :send_file_to_irc

  MAX_FILE_SIZE = 100.megabytes
  GROUP_WINDOW = 5.minutes
  CHAT_TYPES = %w[privmsg action notice].freeze
  MEMBERSHIP_TYPES = %w[join part quit].freeze
  PLAYBACK_STAMP = /\A\[(\d{1,2}):(\d{2})(?::(\d{2}))?\]\s+/

  def self.create_outgoing!(server:, parts:, target:, message_type:)
    parts.map do |part|
      create!(
        server: server,
        channel: target.is_a?(Channel) ? target : nil,
        target: target.is_a?(Channel) ? nil : target,
        sender: server.nickname,
        content: part,
        message_type: message_type
      )
    end
  end

  def from_me?(current_nickname)
    return false if current_nickname.blank?
    sender.downcase == current_nickname.downcase
  end

  def highlight?(current_nickname)
    return false if current_nickname.blank?
    return false if from_me?(current_nickname)
    return false unless %w[privmsg action].include?(message_type)
    content.present? && content.match?(/\b#{Regexp.escape(current_nickname)}\b/i)
  end

  def playback_time
    hour, minute, second = content.to_s.match(PLAYBACK_STAMP)&.captures&.map(&:to_i)
    return unless hour && hour < 24 && minute < 60

    received = (created_at || Time.current).utc
    stamp = received.change(hour: hour, min: minute, sec: second.to_i)
    stamp -= 1.day if stamp > received + 1.minute
    stamp.in_time_zone(zone)
  end

  def display_content
    content.to_s.sub(PLAYBACK_STAMP, "")
  end

  def local_time
    playback_time || created_at.in_time_zone(zone)
  end

  def starts_new_day?(previous)
    previous.nil? || previous.local_time.to_date != local_time.to_date
  end

  def membership?
    MEMBERSHIP_TYPES.include?(message_type)
  end

  def system?
    !CHAT_TYPES.include?(message_type) || sender.to_s.start_with?("*")
  end

  def continues?(previous)
    return false unless previous
    return false if starts_new_day?(previous)
    return false unless message_type == "privmsg" && previous.message_type == "privmsg"
    return false unless sender.casecmp?(previous.sender)

    created_at - previous.created_at < GROUP_WINDOW
  end

  def file_kind
    return unless file.attached?

    if file.image?
      :image
    elsif file.video?
      :video
    elsif file.audio?
      :audio
    elsif file.content_type == "application/pdf"
      :pdf
    else
      :download
    end
  end

  private

  def zone
    server&.user&.zone || Time.zone
  end

  def broadcast_message
    locals = { previous: previous_in_stream }

    if channel
      broadcast_append_to channel, target: "messages", locals: locals
    elsif target.present?
      broadcast_append_to [ server, :dm, target.downcase ], target: "pm_messages", locals: locals
    else
      broadcast_append_to [ server, :server ], target: "server_messages", locals: locals
    end
  end

  def previous_in_stream
    Message.where(server_id: server_id, channel_id: channel_id, target: target)
           .where("id < ?", id)
           .order(id: :desc)
           .first
  end

  def broadcast_sidebar_update
    return unless channel
    user_id = Current.user_id || Current.user&.id
    return unless user_id

    broadcast_replace_to(
      "sidebar_#{user_id}",
      target: "channel_#{channel.id}_sidebar",
      partial: "shared/channel_sidebar_item",
      locals: { channel: channel }
    )
  end

  def validate_file_size
    return unless file.attached?
    if file.byte_size > MAX_FILE_SIZE
      errors.add(:file, "must be less than 100MB")
    end
  end

  def set_content_from_file
    return unless file.attached?
    return unless channel

    update_column(:content, Rails.application.routes.url_helpers.rails_blob_url(file))
  end

  def send_file_to_irc
    return unless file.attached?
    return unless channel

    InternalApiClient.send_command(
      server_id: server_id,
      command: "privmsg",
      params: { target: channel.name, message: content }
    )
  rescue InternalApiClient::ConnectionNotFound, InternalApiClient::ServiceUnavailable
  end
end
