namespace :passports do
  desc 'Report legacy matches by code. Pass APPLY=yes to populate only unambiguous blank selections.'
  task backfill: :environment do
    puts JSON.pretty_generate(PassportCatalog::Backfill.call(apply: ENV['APPLY'] == 'yes'))
  end
end
