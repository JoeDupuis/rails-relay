// Configure your import map in config/importmap.rb. Read more: https://github.com/rails/importmap-rails
import { Turbo } from "@hotwired/turbo-rails"
import "controllers"

const refresh = Turbo.StreamActions.refresh

Turbo.StreamActions.refresh = function() {
  const echoOfOwnRequest = Turbo.session.recentRequests.has(this.requestId)
  if (!echoOfOwnRequest) refresh.call(this)
}
