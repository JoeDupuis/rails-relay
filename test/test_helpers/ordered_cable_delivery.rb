require "action_cable/subscription_adapter/test"

module OrderedCableDelivery
  private

  def new_subscriber_map
    ActionCable::SubscriptionAdapter::SubscriberMap.new
  end
end

ActionCable::SubscriptionAdapter::Test.prepend(OrderedCableDelivery)
