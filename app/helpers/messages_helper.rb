module MessagesHelper
  URL_REGEX = %r{(https?://[^\s<>\[\]]+)}i
  CODE_REGEX = /`([^`\n]+)`/

  def format_message(message)
    content = case message.message_type
    when "join"
      "#{message.sender} joined"
    when "part"
      "#{message.sender} left" + (message.content.present? ? " (#{message.content})" : "")
    when "quit"
      "#{message.sender} quit" + (message.content.present? ? " (#{message.content})" : "")
    when "kick"
      "#{message.sender} #{message.content}"
    when "topic"
      "#{message.sender} changed topic to: #{message.content}"
    when "nick"
      "#{message.sender} is now known as #{message.content}"
    else
      message.display_content
    end

    linkify(content, mention: message.system? ? nil : message.server&.nickname)
  end

  def message_time(message)
    message.playback_time || message.local_time.strftime("%H:%M")
  end

  def day_label(message)
    day = message.local_time.to_date
    today = Time.current.in_time_zone(message.server.user.zone).to_date

    if day == today
      "Today"
    elsif day == today - 1
      "Yesterday"
    elsif day.year == today.year
      day.strftime("%a, %b %-d")
    else
      day.strftime("%b %-d, %Y")
    end
  end

  def membership_summary(messages)
    joined = messages.select { |message| message.message_type == "join" }.map(&:sender).uniq
    left = messages.reject { |message| message.message_type == "join" }.map(&:sender).uniq
    [ summarize_nicks(joined, "joined"), summarize_nicks(left, "left") ].compact.join(" · ")
  end

  def avatar_hue(nick)
    Zlib.crc32(nick.to_s.downcase) % 360
  end

  def current_nickname
    (@channel || @conversation)&.server&.nickname
  end

  private

  def summarize_nicks(nicks, verb)
    case nicks.size
    when 0 then nil
    when 1 then "#{nicks.first} #{verb}"
    when 2 then "#{nicks.first} and #{nicks.last} #{verb}"
    else "#{nicks.first} and #{nicks.size - 1} others #{verb}"
    end
  end

  def linkify(text, mention: nil)
    return text if text.blank?

    ERB::Util.html_escape(text).to_str.split(URL_REGEX).each_with_index.map { |part, index|
      index.odd? ? %(<a href="#{part}" target="_blank" rel="noopener noreferrer">#{part}</a>) : decorate(part, mention)
    }.join.html_safe
  end

  def decorate(text, mention)
    text = text.gsub(CODE_REGEX) { %(<code>#{$1}</code>) }
    return text if mention.blank?

    text.gsub(/(?<![\w-])(#{Regexp.escape(ERB::Util.html_escape(mention))})(?![\w-])/i) { %(<mark class="mention">#{$1}</mark>) }
  end
end
