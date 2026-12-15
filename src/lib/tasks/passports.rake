namespace :passports do
  desc 'Preview registered and recently updated guest matches by code. APPLY=yes fills eligible blanks.'
  task backfill: :environment do
    puts JSON.pretty_generate(PassportCatalog::Backfill.call(apply: ENV['APPLY'] == 'yes'))
  end
end
