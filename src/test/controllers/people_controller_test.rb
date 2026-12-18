require 'test_helper'

class PeopleControllerTest < ActionDispatch::IntegrationTest
  include Devise::Test::IntegrationHelpers
  
  setup do
    @user = users(:Sally)
    sign_in @user
    @person = people(:sally_person)
  end

  test 'traveler forms submit codes and persist the matching country' do
    get edit_person_url(@person, locale: 'en')
    assert_select 'select[name="person[passport_code]"] option[value="IN"]'
    patch person_url(@person, locale: 'en'), params: { person: { passport_code: 'IN' } }
    assert_equal 'IN', @person.reload.passport.code
  end

  test 'should get index' do
    get people_url(locale: 'en')
    assert_response :success
    assert_select 'h1', text: /Manage travelers/i
  end

  test 'passport guidance stays with traveler status and explains BOTC specifically' do
    %w[US GB-BOTC IE CY IN UA].each do |code|
      @person.update!(passport_category: PassportCategory.resolve(code))
      get people_url(locale: 'en')
      assert_response :success
      assert_select '.person-passport-cell', text: /#{Regexp.escape(@person.passport.localized_name)}/ do
        assert_select '.passport-reference-links a[href=?][target="_blank"]', PassportCatalog.official_guidance_url
        assert_select '.passport-reference-links a[href=?]', passport_guide_path(locale: :en, passport: @person.passport.guide_slug)
        assert_select '.passport-document-note', count: code == 'GB-BOTC' ? 1 : 0
      end
    end
  end

  test 'manage travelers only renders the desktop planner sidebar' do
    @person.update!(passport_category: PassportCategory.resolve('US'))
    get people_url(locale: 'en')
    assert_response :success
    assert_select '.calendar-sidebar', count: 1
    assert_select '.calendar-sidebar-col.d-none.d-lg-block .calendar-sidebar-status', count: 1
  end

  test 'should show all user people' do
    get people_url(locale: 'en')
    assert_response :success
    assert_select 'table tbody tr', count: @user.people.count
  end

  test 'single person notice uses informational styling' do
    @user.people.where.not(id: @person.id).destroy_all

    get people_url(locale: 'en')

    assert_response :success
    assert_select '.alert.alert-info.people-info-notice[role="note"]', text: /You currently have one person/, count: 1
    assert_select '.alert.alert-warning, .alert.alert-danger', count: 0
  end

  test 'should get new' do
    get new_person_url(locale: 'en')
    assert_response :success
    assert_select 'form'
  end

  test 'anonymous visitors cannot access person edit pages discovered by crawlers' do
    sign_out @user

    assert_raises(ActiveRecord::RecordNotFound) do
      get edit_person_url(@person, locale: 'en')
    end
  end

  test 'should create person' do
    assert_difference('Person.count') do
      post people_url(locale: 'en'), params: {
        person: {
          first_name: 'New',
          last_name: 'Person',
          passport_code: countries(:Australia).country_code
        }
      }
    end

    assert_redirected_to people_url(locale: 'en')
    assert_equal 'Person was successfully created.', flash[:notice]
  end

  test 'tracks additional person creation event' do
    tracked = []

    with_analytics_tracking_stub(tracked) do
      post people_url(locale: 'en'), params: {
        person: {
          first_name: 'Analytics',
          last_name: 'Person',
          passport_code: countries(:Australia).country_code
        }
      }
    end

    assert_redirected_to people_url(locale: 'en')
    assert_equal 'people_create_additional_person', tracked.dig(0, 0)
    assert_equal 'people', tracked.dig(0, 1, :category)
    assert_equal 'create_additional_person', tracked.dig(0, 1, :action)
  end

  test 'should not create person without first_name' do
    assert_no_difference('Person.count') do
      post people_url(locale: 'en'), params: {
        person: {
          last_name: 'Test',
          passport_code: countries(:Australia).country_code
        }
      }
    end
    assert_response :unprocessable_entity
  end

  test 'saving traveler settings opened from Visas returns to Visas' do
    @person.update!(passport_category: PassportCategory.resolve('IN'), visa_tracking_enabled: true)
    get edit_person_path(@person, locale: 'de', return_to: 'visas')
    assert_response :success
    assert_select 'input[type=hidden][name=return_to][value=visas]'
    assert_select 'a.btn-secondary[href=?]', private_visas_path(locale: 'de')

    patch person_path(@person, locale: 'de'), params: {
      return_to: 'visas',
      person: { first_name: '', visa_tracking_enabled: '0' }
    }
    assert_response :unprocessable_entity
    assert_select 'input[type=hidden][name=return_to][value=visas]'
    assert_select 'a.btn-secondary[href=?]', private_visas_path(locale: 'de')
    assert @person.reload.visa_tracking?

    patch person_path(@person, locale: 'de'), params: {
      return_to: 'visas',
      person: { first_name: @person.first_name, visa_tracking_enabled: '0' }
    }
    assert_redirected_to private_visas_path(locale: 'de')
    refute @person.reload.visa_tracking?
  end

  test 'an unrecognized edit return destination falls back to Manage Travellers' do
    patch person_path(@person, locale: 'en'), params: {
      return_to: 'unknown',
      person: { first_name: 'Updated' }
    }
    assert_redirected_to people_path(locale: 'en')
    assert_equal 'Updated', @person.reload.first_name
  end

  test 'should get edit' do
    get edit_person_url(@person, locale: 'en')
    assert_response :success
    assert_select 'form'
  end

  test 'should update person' do
    patch person_url(@person, locale: 'en'), params: {
      person: {
        first_name: 'Updated',
        last_name: 'Name'
      }
    }
    assert_redirected_to people_url(locale: 'en')
    @person.reload
    assert_equal 'Updated', @person.first_name
    assert_equal 'Name', @person.last_name
  end

  test 'should not update person with invalid data' do
    patch person_url(@person, locale: 'en'), params: {
      person: {
        first_name: ''
      }
    }
    assert_response :unprocessable_entity
    @person.reload
    assert_not_equal '', @person.first_name
  end

  test 'should destroy person if not the last one' do
    # Create another person
    other_person = Person.create!(
      user: @user,
      first_name: 'Another',
      passport_category: passport_categories(:passport_AU),
      is_primary: false
    )

    assert_difference('Person.count', -1) do
      delete person_url(other_person, locale: 'en')
    end

    assert_redirected_to people_url(locale: 'en')
  end

  test 'should not destroy last person' do
    # Delete all but one person
    @user.people.where.not(id: @person.id).destroy_all

    assert_no_difference('Person.count') do
      delete person_url(@person, locale: 'en')
    end

    assert_redirected_to people_url(locale: 'en')
    assert_match /Cannot delete the primary person/, flash[:alert]
  end

  test 'should set current person' do
    alt_person = people(:sally_person_alt)
    
    post set_current_person_url(alt_person, locale: 'en')
    assert_redirected_to root_url(locale: 'en')
    assert_equal alt_person.id, session[:current_person_id]
  end

  test 'should not set current person for other user' do
    other_person = people(:test1_person)
    
    assert_raises(ActiveRecord::RecordNotFound) do
      post set_current_person_url(other_person, locale: 'en')
    end
  end

  test 'should make person primary' do
    alt_person = people(:sally_person_alt)
    
    post make_primary_person_url(alt_person, locale: 'en')
    assert_redirected_to people_url(locale: 'en')
    
    @person.reload
    alt_person.reload
    
    assert_not @person.is_primary
    assert alt_person.is_primary
  end

  test 'should not make other user person primary' do
    other_person = people(:test1_person)
    
    assert_raises(ActiveRecord::RecordNotFound) do
      post make_primary_person_url(other_person, locale: 'en')
    end
  end

  test 'existing guest users can access people pages' do
    # Logout current user
    sign_out :user

    guest = User.create!(
      guest: true,
      email: "people-guest-#{SecureRandom.hex(6)}@example.com",
      password: 'password',
      first_name: 'Guest',
      last_name: 'User',
      initial_passport: passport_categories(:passport_US)
    )
    import_guest_calculation(guest)
    assert_response :redirect

    # Access as guest
    get people_url(locale: 'en')
    assert_response :success
  end

  private

  def with_analytics_tracking_stub(tracked)
    original = Analytics::GoogleMeasurementProtocol.method(:track)
    Analytics::GoogleMeasurementProtocol.define_singleton_method(:track) do |event_name, request:, params:|
      tracked << [event_name, params]
    end
    yield
  ensure
    Analytics::GoogleMeasurementProtocol.define_singleton_method(:track, original)
  end
end
