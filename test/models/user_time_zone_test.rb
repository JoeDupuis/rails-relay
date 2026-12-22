require "test_helper"

class UserTimeZoneTest < ActiveSupport::TestCase
  test "remembers a valid time zone and ignores junk" do
    user = users(:joe)

    user.remember_time_zone!("America/Vancouver")
    assert_equal "America/Vancouver", user.reload.time_zone

    user.remember_time_zone!("Not/AZone")
    assert_equal "America/Vancouver", user.reload.time_zone
  end

  test "falls back to UTC" do
    assert_equal "UTC", User.new.zone.name
  end
end
