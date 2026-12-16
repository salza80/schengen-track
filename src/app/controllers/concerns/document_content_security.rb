# frozen_string_literal: true

module DocumentContentSecurity
  extend ActiveSupport::Concern

  included do
    # A before_action can render the passport prompt and halt the chain, skipping
    # after_action. Wrap it so the layout has registered its hashes before we read them.
    around_action :with_document_content_security
  end

  private

  def with_document_content_security
    yield

    # Sensitive-token controllers supply a stronger, script-free policy.
    return if response.headers['Content-Security-Policy'].present?

    request.content_security_policy_nonce_generator = nil if @public_static_page
    hashes = Array(request.env['schengen.trusted_script_integrities']).map { |hash| "'#{hash}'" }
    return if hashes.empty?

    policy = request.content_security_policy.clone
    # AdSense requires eval; strict-dynamic limits script elements to the
    # fingerprinted entrypoints and scripts they load. Inline handlers stay off.
    policy.script_src "'strict-dynamic'", "'unsafe-eval'", *hashes
    request.content_security_policy = policy
  end
end
