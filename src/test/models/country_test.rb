require 'test_helper'

class CountryTest < ActiveSupport::TestCase

  test 'retirement removes obsolete columns and preserves passport reporting and traveller references' do
    db = ActiveRecord::Base.connection
    retired = %w[visa_required biometric_required affiliate_booking_html]
    assert db.column_exists?(:countries, :nationality, :string)
    assert db.column_exists?(:countries, :additional_visa_waiver, :boolean)
    assert_empty db.columns(:countries).map(&:name) & retired
    %i[users people].each do |table|
      refute db.column_exists?(table, :nationality_id)
      refute db.index_exists?(table, :nationality_id)
    end
    refute db.foreign_key_exists?(:people, :countries, column: :nationality_id)
    assert db.foreign_key_exists?(:people, :passport_categories)
    assert db.index_exists?(:people, :passport_category_id)
    assert db.column_exists?(:people, :visa_tracking_enabled)
    assert_empty %w[code freedom_of_movement requirement revision] - db.columns(:passport_categories).map(&:name)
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
