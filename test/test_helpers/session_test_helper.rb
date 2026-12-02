module SessionTestHelper
  def sign_in_as(user)
    Current.session = user.sessions.create!

    ActionDispatch::TestRequest.create.cookie_jar.tap do |cookie_jar|
      cookie_jar.signed[:session_id] = Current.session.id
      if defined?(page)
        page.driver.browser.cookies.set(name: "session_id", value: cookie_jar[:session_id], url: page.server.base_url)
      else
        cookies[:session_id] = cookie_jar[:session_id]
      end
    end
  end

  def sign_out
    if defined?(page)
        Current.session&.destroy!
        page.driver.browser.cookies.remove(name: "session_id", url: page.server.base_url)

    else
        Current.session&.destroy!
        cookies.delete(:session_id)
    end
  end
end
