require 'test_helper'
require 'pry'

class CalculatorTest < ActiveSupport::TestCase


  test 'test shengen days count' do
    person = people(:test1_person)
    as =  Schengen::Calculator.new(person)
    a =as.find_visit(visits(:testvisit1).id)

    assert_equal 60, a.schengen_days

    a = as.find_visit(visits(:testvisit2).id)
    assert_equal 60, a.schengen_days

    a = as.find_visit(visits(:testvisit3).id)
    assert_equal 90, a.schengen_days
    assert_equal 0, a.schengen_overstay_days
    a = as.find_visit(visits(:testvisit4).id)
    assert_equal 92, a.schengen_days
  end

  test 'no_days_continuous in schengen' do
    person = people(:test1_person)
    as =  Schengen::Calculator.new(person)
    a = as.find_visit(visits(:testvisit1).id)
    assert_equal 60, a.no_days_continuous_in_schengen
    a = as.find_visit(visits(:testvisit2).id)
    assert_equal 0, a.no_days_continuous_in_schengen
    a = as.find_visit(visits(:testvisit3).id)
    assert_equal 30, a.no_days_continuous_in_schengen
    a = as.find_visit(visits(:testvisit4).id)
    assert_equal 32, a.no_days_continuous_in_schengen
    a = as.find_visit(visits(:testvisit5).id)
    assert_equal 10, a.no_days_continuous_in_schengen
  end


  test 'test schengen_days count single visit' do
    person = people(:test2_person)
    as =  Schengen::Calculator.new(person)
    a = as.visits[0] 
    assert_equal 10, a.schengen_days
  end

  test 'schengen_days remaining' do
    person = people(:test1_person)
    as =  Schengen::Calculator.new(person)
    a = as.find_visit(visits(:testvisit1).id)
    assert_equal 30, a.schengen_days_remaining
  end

  test 'schengen_overstay test' do
    person = people(:sally_person)
    as =  Schengen::Calculator.new(person)
    a = as.find_visit(visits(:one).id)
    assert_not a.schengen_overstay?
    assert_not as.schengen_overstay?

    person = people(:test1_person)
    as =  Schengen::Calculator.new(person)
    a = as.find_visit(visits(:testvisit4).id)
    assert a.schengen_overstay?
    assert as.schengen_overstay?
  end

  test 'test shengen days when user is from schengen country' do
    person = people(:eu_person)
    as = Schengen::Calculator.new(person)
    a = as.find_visit(visits(:testeu1).id)
    assert_equal 0, a.schengen_days
  end

  test 'a trip outside Schengen keeps the rolling count without inheriting the overstay' do
    person = people(:sally_person)
    person.visits.delete_all
    inside = person.visits.create!(country: countries(:Germany), entry_date: '2026-01-01', exit_date: '2026-04-01')
    outside = person.visits.create!(country: countries(:Australia), entry_date: '2026-04-01', exit_date: '2026-04-05')

    calc = Schengen::Calculator.new(person)
    assert_equal 1, calc.find_visit(inside.id).schengen_overstay_days
    assert_equal 91, calc.find_visit(outside.id).schengen_days
    refute calc.find_visit(outside.id).schengen_overstay?
    assert_equal 0, calc.find_visit(outside.id).schengen_overstay_days
    csv = CSV.parse(calc.to_csv, headers: true)
    assert_equal %w[true false], csv['In Schengen Area']
    assert_equal %w[1 0], csv.map { |row| row['Schengen Days Overstay'] }
  end

  test 'test single entry' do
    person = people(:visa_required_person)
    as = Schengen::Calculator.new(person)

    a = as.find_visit(visits(:visaSingleEntry1).id)
    assert_equal 30, a.schengen_days

    a = as.find_visit(visits(:visaSingleEntry2).id)
    assert_equal 30, a.schengen_days

    a = as.find_visit(visits(:visaSingleEntry3).id)
    assert_equal(36, a.schengen_days)
    assert_equal(0, a.schengen_overstay_days)
    assert_equal(6, a.visa_overstay_days)
  end

  test 'test two entry schengen visa' do
    person = people(:visa_required_person)
    as = Schengen::Calculator.new(person)
    
    a = as.find_visit(visits(:visaTwoEntry1).id)
    assert_equal 30, a.schengen_days

    a = as.find_visit(visits(:visaTwoEntry2).id)
    assert_equal 30, a.schengen_days

    a = as.find_visit(visits(:visaTwoEntry3).id)
    assert_equal 36, a.schengen_days

    a = as.find_visit(visits(:visaTwoEntry4).id)
    assert_equal(39, a.schengen_days)
    assert_equal(false, a.visa_entry_overstay?)
    assert_equal(0, a.visa_overstay_days)
    assert_equal(0, a.visa_date_overstay_days)

    a = as.find_visit(visits(:visaTwoEntry5).id)
    assert_equal(49, a.schengen_days)
    assert_equal(10, a.visa_overstay_days)
    assert_equal(true, a.visa_entry_overstay?)

    a = as.find_visit(visits(:visaTwoEntry6).id)
    assert_equal(10, a.schengen_days)
    assert_equal(10, a.visa_overstay_days)
    assert_equal(true, a.visa_entry_overstay?)
    assert_equal(10, a.visa_date_overstay_days)

    # v = Visa.new
    # v.start_date = '2012-06-30'
    # v.end_date = '2012-12-30'
    # v.visa_type = 'S'
    # v.no_entries = 0
    # v.person = a.person
    # v.save
    # a.save
    # assert_equal(10, a.schengen_days)
    # assert_equal(0, a.visa_overstay_days)
  end

  test 'long trips report the rolling days used rather than the lifetime total' do
    calc = Schengen::Calculator.new(people(:big_visits_person))

    %i[bigvisit1 bigvisit2 bigvisit3].each do |fixture|
      assert_equal 180, calc.find_visit(visits(fixture).id).schengen_days
    end
    assert_equal 141, calc.find_visit(visits(:bigvisit4).id).schengen_days
    assert calc.schengen_overstay?
  end

  test 'no visa visit' do
    person = people(:visa_required_person)
    as = Schengen::Calculator.new(person)
    a = as.find_visit(visits(:noVisaVisit1).id)
    assert_equal true, a.visa_required?
    assert_equal false, a.visa_exists?
    
    assert_equal 7, a.schengen_days
    assert_equal 0, a.schengen_days_remaining
  end

   test 'enter exit on same day' do
    person = people(:mini_test_person)
    as = Schengen::Calculator.new(person)

    a = as.find_visit(visits(:mini1).id)
    assert_equal 5, a.schengen_days
    a = as.find_visit(visits(:mini2).id)
    assert_equal 5, a.schengen_days
    a = as.find_visit(visits(:mini3).id)
    assert_equal 6, a.schengen_days

    a = as.find_visit(visits(:mini4).id)
    assert_equal 6, a.schengen_days

    a = as.find_visit(visits(:mini5).id)
    assert_equal 7, a.schengen_days

    a = as.find_visit(visits(:mini6).id)
    assert_equal 7, a.schengen_days

  end


  test 'test max remaining days' do
    person = people(:max_remaining_person)
    travel_to Date.new(2017, 9, 9) do
      as =  Schengen::Calculator.new(person)
      assert_equal Date.new(2017,9,9), as.next_entry_days.last.the_date
    end
 
  end

  test 'test (bugfix) shengen days count' do
    person = people(:bugfix_person)
    as =  Schengen::Calculator.new(person)
    a = as.visits.last

    assert_equal 91, a.schengen_days

    assert_equal 1, a.schengen_overstay_days

  end
end
