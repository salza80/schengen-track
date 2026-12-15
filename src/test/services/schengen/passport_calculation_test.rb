require 'test_helper'

class PassportCalculationTest < ActiveSupport::TestCase
  setup do
    travel_to Time.zone.local(2026, 10, 30, 12)
    @person = people(:sally_person)
    @person.visits.delete_all
    @person.visas.delete_all
    @trip = @person.visits.create!(country: countries(:Germany), entry_date: '2026-09-01', exit_date: '2026-10-30')
  end

  test 'the same saved trip follows the selected passport even when the legacy nationality differs' do
    # Expectations are independent of the catalog being tested. Switch back to
    # a limited passport after free movement to catch stale traveller state.
    %w[US GB-BOTC GB-BNO GB-BOC GB-BPP GB-BS UA DK-FO DE DK-GL IN US].each do |code|
      @person.update!(passport_category: PassportCategory.resolve(code))
      assert_equal code, @person.reload.passport&.code
      calendar = Schengen::Days::Calculator.new(@person)
      day = calendar.find_by_date(@trip.exit_date)
      trip = Schengen::Calculator.new(@person).find_visit(@trip.id)
      assert_equal (code == 'IN'), day.visa_warning?, code

      if %w[DE DK-GL].include?(code)
        assert day.freedom_of_movement?, code
        assert_nil calendar.maximum_stay_from(@trip.exit_date + 1), code
        assert_empty calendar.next_entry_days, code
        assert_equal 0, trip.schengen_days, code
      else
        refute day.freedom_of_movement?, code
        assert_equal 60, day.schengen_days_count, code
        assert_equal 30, day.max_remaining_days, code
        assert_equal 60, trip.schengen_days, code
      end
    end
  end

  test 'recording a visa changes the warning without changing the rolling count or overstay boundary' do
    @person.update!(passport_category: PassportCategory.resolve('IN'))
    @trip.update!(exit_date: '2026-11-30')
    [false, true].each do |recorded|
      if recorded
        @person.visas.create!(visa_type: 'S', start_date: @trip.entry_date, end_date: @trip.exit_date, no_entries: 0)
      end
      calendar = Schengen::Days::Calculator.new(@person.reload)
      [60, 90, 91].each do |used|
        day = calendar.find_by_date(@trip.entry_date + used - 1)
        assert_equal !recorded, day.visa_warning?
        assert_equal used, day.schengen_days_count
        assert_equal [90 - used, 0].max, day.max_remaining_days
        assert_equal (used == 91), day.overstay?
      end
      trip = Schengen::Calculator.new(@person).find_visit(@trip.id)
      assert_equal 91, trip.schengen_days
      assert_equal 1, trip.schengen_overstay_days
    end
  end
end
