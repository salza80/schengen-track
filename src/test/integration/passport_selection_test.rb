require 'test_helper'

class PassportSelectionTest < ActionDispatch::IntegrationTest
  include Devise::Test::IntegrationHelpers

  test 'forms opened before deployment still save the passport selected in the browser' do
    patch calculator_preferences_path(locale: :en, format: :json), params: { nationality_code: 'GB-BOTC' }
    assert_response :success
    assert_equal 'GB-BOTC', session[:calculator_passport_code]

    sign_in users(:Sally)
    person = people(:sally_person)
    patch person_path(person, locale: :en), params: { person: { nationality_code: 'GB-BOTC' } }
    assert_equal 'GB-BOTC', person.reload.passport.code
    patch my_details_path(locale: :en), params: { user: { nationality_code: 'IN' } }
    assert_equal 'IN', person.reload.passport.code
    patch "/en/people/#{person.id}/update_nationality", params: { nationality_code: 'UA' }
    assert_equal 'UA', person.reload.passport.code
    patch person_path(person, locale: :en), params: { person: { passport_code: 'AU', nationality_code: 'US' } }
    assert_equal 'AU', person.reload.passport.code
  end

  test 'an open registration form overrides the previous anonymous choice' do
    patch calculator_preferences_path(locale: :en), params: { passport_code: 'US' }
    email = "cutover-#{SecureRandom.hex(8)}@example.com"
    post user_registration_path(locale: :en), params: {
      user: { first_name: 'Guest', last_name: 'Traveller', email: email, nationality_code: 'GB-BOTC',
              password: 'password123', password_confirmation: 'password123' }
    }
    assert_redirected_to private_visits_path(locale: :en)
    assert_equal 'GB-BOTC', User.find_by!(email: email).people.sole.passport.code
  end

  test 'returning travellers choose independently and return to the requested calendar' do
    sign_in users(:Sally)
    person = people(:sally_person)
    person.update!(nationality: nil)
    trips = person.visits.ids.sort
    2.times do
      get private_days_path(locale: :en, year: 2027, month: 8)
      assert_response :success
      assert_select '#required_passport option[selected]:not([value=""])', count: 0
      assert_select '#required_passport option[value="GB-BOTC"]'
      assert_select '#required_passport option[value="GU"]', count: 0
      assert_select '.day-cell', count: 0
    end
    get private_visits_path(locale: :en)
    assert_select '#required_passport'
    assert_select '.calendar-sidebar-status, .mobile-status-metrics, .trip-row', count: 0
    get max_stay_info_visits_path(locale: :en, format: :json), params: { date: '2027-08-01', country_code: 'DE' }
    assert_response :unprocessable_entity
    assert_equal I18n.t('passports.picker'), response.parsed_body['error']
    refute response.parsed_body.key?('max_days')
    get private_visits_path(locale: :en, format: :csv)
    assert_response :unprocessable_entity
    other = people(:sally_person_alt)
    post set_current_person_path(other, locale: :en)
    get private_visits_path(locale: :en)
    assert_select '#required_passport', count: 0
    post set_current_person_path(person, locale: :en)
    follow_redirect!
    assert_select '#required_passport'
    patch update_passport_person_path(person, locale: :en),
          params: { passport_code: 'GB-BOTC', destination: 'days', year: 2027, month: 8 }
    assert_redirected_to private_days_path(locale: :en, year: 2027, month: 8)
    follow_redirect!
    assert_select '#required_passport', count: 0
    assert_equal 'GB-BOTC', person.reload.passport.code
    assert_equal 'AU', other.reload.passport.code
    assert_equal trips, person.visits.ids.sort
  end

  test 'an existing passport cannot be cleared by traveller or account edits' do
    sign_in users(:Sally)
    person = people(:sally_person)
    person.update!(passport_category: PassportCategory.resolve('GB-BOTC'))
    get edit_person_path(person, locale: :en)
    assert_select '#person_passport_code[required] option[value=""]', count: 0
    assert_select '#person_passport_code[required] option[value="GB-BOTC"][selected]'
    patch person_path(person, locale: :en), params: { person: { passport_code: '' } }
    assert_response :unprocessable_entity
    assert_select '#error_explanation', text: /Choose your passport/
    get my_details_path(locale: :en)
    assert_select '#user_passport_code[required] option[value=""]', count: 0
    assert_select '#user_passport_code[required] option[value="GB-BOTC"][selected]'
    patch my_details_path(locale: :en), params: { user: { passport_code: '' } }
    assert_response :unprocessable_entity
    assert_select '#error_explanation', text: /Choose your passport/
    assert_equal 'GB-BOTC', person.reload.passport.code
  end

  test 'unresolved travellers stay blank on name edits and can still choose a passport' do
    sign_in users(:Sally)
    person = people(:sally_person)
    person.update!(nationality: nil)
    get edit_person_path(person, locale: :en)
    assert_select '#person_passport_code:not([required]) option[value=""]'
    patch person_path(person, locale: :en), params: { person: { first_name: 'Edited', passport_code: '' } }
    assert_redirected_to people_path(locale: :en)
    assert_equal 'Edited', person.reload.first_name
    assert_nil person.passport
    patch person_path(person, locale: :en), params: { person: { passport_code: 'IN' } }
    assert_equal 'IN', person.reload.passport.code
  end

  test 'switching to an unresolved traveller on Calendar keeps the requested date through confirmation' do
    sign_in users(:Sally)
    other = people(:sally_person_alt)
    other.update!(nationality: nil)
    calendar = private_days_url(locale: :de, year: 2027, month: 8, day: 14)
    get calendar
    post set_current_person_path(other, locale: :de), headers: { 'HTTP_REFERER' => calendar }
    assert_redirected_to calendar
    follow_redirect!
    assert_select '#required_passport'
    fields = Nokogiri::HTML(response.body).at_css('#required_passport').ancestors('form').first
    data = fields.css('input[type=hidden]').to_h { |input| [input['name'], input['value']] }
    patch fields['action'], params: data.merge('passport_code' => 'GB-BOTC')
    assert_redirected_to calendar
    follow_redirect!
    assert_select '#required_passport', count: 0
    assert_equal 'GB-BOTC', other.reload.passport.code
  end

  test 'changing the primary traveller cannot resolve a legacy conflict by accident' do
    sign_in users(:Sally)
    primary = people(:sally_person)
    primary.update!(nationality: countries(:USA))
    other = people(:sally_person_alt)
    post make_primary_person_path(other, locale: :en)
    assert_redirected_to edit_person_path(primary, locale: :en)
    assert_nil primary.reload.passport
    assert primary.is_primary?
    primary.update!(passport_category: PassportCategory.resolve('GB-BOTC'))
    other.update!(nationality: countries(:USA))
    post make_primary_person_path(other, locale: :en)
    assert other.reload.is_primary?
    assert_equal 'US', other.passport.code
    assert_equal 'GB-BOTC', primary.reload.passport.code
  end

  test 'confirming a passport from the visa page works without a referrer' do
    sign_in users(:Sally)
    person = people(:sally_person)
    person.update!(nationality: nil)
    get private_visas_path(locale: :en)
    assert_select '#required_passport'
    patch update_passport_person_path(person, locale: :en),
          params: { passport_code: 'IN', destination: 'visas' }
    assert_redirected_to private_visas_path(locale: :en)
    follow_redirect!
    assert_response :success
    assert_select '#required_passport', count: 0
  end

  test 'guest claims with unresolved selections stay blank until explicitly selected' do
    guest = User.create!(first_name: 'Guest', last_name: 'User', guest: true,
                         email: 'legacy-guest@example.org', password: 'password')
    copy = import_guest_calculation(guest)
    get private_visits_path(locale: :en)
    assert_select '#required_passport'
    patch update_passport_person_path(copy.people.first, locale: :en), params: { passport_code: 'US' }
    follow_redirect!
    assert_select '#required_passport', count: 0
    assert_equal 'US', copy.people.first.passport.code
  end

  test 'passport-only guide URL and anonymous first save preserve the code without inventing a country' do
    get '/en/about/GB-BOTC'
    assert_response :success
    assert_select '#user_passport_code option[value="GB-BOTC"][selected]'
    patch calculator_preferences_path(locale: :en, format: :json), params: { passport_code: 'GU' }
    assert_response :unprocessable_entity
    patch calculator_preferences_path(locale: :en), params: { passport_code: 'GB-BOTC' }
    post visits_path(locale: :en), params: {
      visit: { entry_date: '2027-03-01', exit_date: '2027-03-02', country_id: countries(:Germany).id }
    }
    person = Person.find(session[:current_person_id])
    assert_nil person.nationality_id
    assert_equal 'GB-BOTC', person.passport.code
  end
end
