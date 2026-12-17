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
  desc 'Build country catalogues, localized sitemaps and their index'
  task sitemaps: :generate do
    CountryCatalog::SitemapGenerator.generate!
  end
end
