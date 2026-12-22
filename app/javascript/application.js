// Configure your import map in config/importmap.rb. Read more: https://github.com/rails/importmap-rails
import { Turbo } from "@hotwired/turbo-rails"
import "controllers"

const timeZone = Intl.DateTimeFormat().resolvedOptions().timeZone
if (timeZone) document.cookie = `time_zone=${encodeURIComponent(timeZone)}; path=/; max-age=31536000; samesite=lax`

const refresh = Turbo.StreamActions.refresh

Turbo.StreamActions.refresh = function() {
  const echoOfOwnRequest = Turbo.session.recentRequests.has(this.requestId)
  if (!echoOfOwnRequest) refresh.call(this)
}
