require 'test_helper'

class TripOverstayTest < ActiveSupport::TestCase
  setup do
    @person = people(:sally_person)
    @start = Date.new(2026, 1, 1)
  end

  def stay(start, finish, country = :Germany)
    Visit.new(entry_date: @start + start - 1, exit_date: @start + finish - 1, country: countries(country))
  end

  test 'the rolling window caps at 180 but the trip count continues' do
    [90, 91, 180, 181, 214].each do |length|
      visit = stay(1, length)
      calc = Schengen::Days::Calculator.new(@person, visits: [visit])
      stats = calc.trip_overstay(visit, today: @start + 90)
      if length == 90
        assert_nil stats
      else
        assert_equal length - 90, stats[:total]
        assert_equal length - 91, stats[:forecast]
        assert_equal @start + 90, stats[:first]
      end
      assert_equal [length, 180].min, calc.find_by_date(visit.exit_date).schengen_days_count
    end
  end

  test 'prior history, shared dates, gaps and outside days' do
    first = stay(1, 89)
    transfer = stay(89, 91)
    outside = stay(91, 96, :Australia)
    last = stay(100, 103)
    calc = Schengen::Days::Calculator.new(@person, visits: [first, transfer, outside, last])
    assert_nil calc.trip_overstay(first)
    assert_equal 1, calc.trip_overstay(transfer)[:total]
    assert_nil calc.trip_overstay(outside)
    assert_equal 4, calc.trip_overstay(last)[:total]
    assert_equal last.entry_date, calc.trip_overstay(last)[:first]
  end
end
