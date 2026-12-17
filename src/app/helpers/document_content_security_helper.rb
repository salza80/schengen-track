# frozen_string_literal: true

module DocumentContentSecurityHelper
  # Exact, static bytes only. Run before the first paint without another asset request.
  PLANNER_BOOT = <<~'JS'.strip.freeze
    if (/(?:^|;\s*)has_calculator_session=1(?:;|$)/.test(document.cookie)) {
      document.documentElement.classList.add('planner-pending');
      window.plannerFallback = setTimeout(function() {
        window.plannerTimedOut = true;
        document.documentElement.classList.remove('planner-pending');
        document.dispatchEvent(new Event('planner:timeout'));
      }, 8000);
    }
  JS
  PLANNER_HASH = "sha256-#{Base64.strict_encode64(Digest::SHA256.digest(PLANNER_BOOT))}".freeze

  def planner_boot_tag
    (request.env['schengen.trusted_script_integrities'] ||= []) << PLANNER_HASH
    tag.script(PLANNER_BOOT.html_safe)
  end

  def trusted_javascript_tag(name)
    integrity = asset_integrity(name, type: :javascript)
    raise "Missing asset integrity for #{name}" if integrity.blank?

    hashes = (request.env['schengen.trusted_script_integrities'] ||= [])
    hashes.concat(integrity.split).uniq!
    tag.script(src: asset_path("#{name}.js"), integrity: integrity, crossorigin: 'anonymous', defer: true)
  end
end
