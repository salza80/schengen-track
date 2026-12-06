# Deny browser features this app does not use.
Rails.application.config.permissions_policy do |f|
  f.camera :none
  f.geolocation :none
  f.gyroscope :none
  f.microphone :none
  f.payment :none
  f.usb :none
end
