# Rails' permissions_policy DSL emits the legacy Feature-Policy header.
Rails.application.config.action_dispatch.default_headers['Permissions-Policy'] =
  'camera=(), geolocation=(), gyroscope=(), microphone=(), payment=(), usb=()'
