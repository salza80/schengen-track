require 'test_helper'

class CountryTest < ActiveSupport::TestCase

  test 'obsolete fields are invisible even before the database drop' do
    assert_empty Country.column_names & %w[visa_required biometric_required nationality additional_visa_waiver affiliate_booking_html]
    [User, Person].each { |model| refute_includes model.column_names, 'nationality_id' }
  end

  test 'should have the necessary required validators' do
    a = Country.new
    assert a.invalid?
    assert_equal [:continent, :country_code, :name, :EU_member_state], a.errors.attribute_names
  end

  test 'should return false to schengen? if no schengen start_date' do
    a = countries(:Australia)
    assert_equal false, a.schengen?
  end

  test 'should return false if schengen start_date is in the future' do
    a = countries(:Croatia)
    a.schengen_start_date = '1/1/2030'
    assert_equal false, a.schengen?
  end

  test 'should return true if schengen start_date is less that date passed in' do
    a = countries(:Croatia)
    assert_equal true, a.schengen?(Date.new(2017, 1, 1))
    assert_equal true, true
  end

  test 'should return true to is_schengen if start_date is earlier than current date' do
    a = countries(:Germany)
    assert_equal true, a.schengen?
  end
end
