namespace :country_catalog do
  desc 'Generate localized, SQL-free country catalogue files'
  task generate: :environment do
    CountryCatalog::Generator.generate!
    puts "Generated country catalogues for #{I18n.available_locales.size} locales"
  end
end

namespace :country_catalog do
  desc 'Check reviewed guidance and upcoming country dates without updating data'
  task audit: :generate do
    require Rails.root.join('lib/guidance_audit')
    audit = GuidanceAudit.new
    report = audit.run(passports: PassportCatalog.all(locale: :en), countries: CountryCatalog.all,
                       policy: PassportCatalog.official_guidance_url, revision: PassportCatalog.revision)
    FileUtils.mkdir_p('tmp')
    File.write('tmp/guidance-audit.json', JSON.pretty_generate(report))
    summary = audit.summary(report)
    puts summary
    File.open(ENV['GITHUB_STEP_SUMMARY'], 'a') { |file| file.write(summary) } if ENV['GITHUB_STEP_SUMMARY']
    abort 'Review missing sources or overdue references' if report[:failed]
  end
end

namespace :country_catalog do
  desc 'Refresh Guide URLs and modification dates in the checked-in sitemaps'
  task sitemaps: :generate do
    date = AboutController::GUIDE_MODIFIED.iso8601
    index_path = Rails.public_path.join('sitemap.xml')
    index = index_path.read
    I18n.available_locales.each do |locale|
      path = Rails.public_path.join("sitemap-#{locale}.xml")
      prefix = locale == I18n.default_locale ? '' : "/#{locale}"
      guide = "#{ApplicationController::CANONICAL_SITE_URL}#{prefix}/about"
      entries = PassportCatalog.all(locale: locale).reject(&:freedom_of_movement).sort_by(&:code).map do |passport|
        url = "#{guide}/#{ERB::Util.url_encode(passport.guide_slug)}"
        "  <url><loc>#{url}</loc><lastmod>#{date}</lastmod></url>"
      end
      xml = path.read
      xml.sub!(/  <!-- Passport Guides -->.*?  <!-- End Passport Guides -->/m) do
        ["  <!-- Passport Guides -->", *entries, "  <!-- End Passport Guides -->"].join("\n")
      end or abort "Missing passport section in #{path}"
      xml.sub!(%r{(<loc>#{Regexp.escape(guide)}</loc>\s*<lastmod>)[^<]+}) { "#{$1}#{date}" }
      path.write(xml)
      newest = xml.scan(%r{<lastmod>([^<]+)</lastmod>}).flatten.max
      index.sub!(%r{(/#{Regexp.escape(path.basename.to_s)}</loc>\s*<lastmod>)[^<]+}) { "#{$1}#{newest}" }
    end
    index_path.write(index)
  end
end
