CountryCatalog::Generator.generate!
CountryCatalog::Importer.call

if Rails.env.development? && User.none?
  User.transaction do
    user = User.create!(email: 'traveller@example.com', password: 'password', first_name: 'Sample',
                        last_name: 'Traveller', initial_passport: PassportCategory.resolve('AU'))
    person = user.people.find_by!(is_primary: true)
    person.visits.create!(entry_date: '2013-01-01', exit_date: '2013-02-01', country: Country.find_by!(country_code: 'DE'))
    person.visits.create!(entry_date: '2013-04-02', exit_date: '2013-05-02', country: Country.find_by!(country_code: 'CZ'))
  end
end
