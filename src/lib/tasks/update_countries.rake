namespace :db do
  desc 'Import continents, destinations and passport categories'
  task update_countries: :environment do
    CountryCatalog::Importer.call
  end
end
