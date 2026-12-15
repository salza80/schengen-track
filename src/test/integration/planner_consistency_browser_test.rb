require 'test_helper'

class PlannerConsistencyBrowserTest < JavascriptIntegrationTest
  test 'the same modal clears the conflict and allows an accurate overstay record' do
    travel_to Time.zone.local(2026, 12, 14, 12)
    person = people(:sally_person)
    person.visits.delete_all
    person.visits.create!(country: countries(:Germany), entry_date: '2026-09-01', exit_date: '2026-10-30')
    user_login
    find('[data-action="add-visit"]', match: :first).click
    assert_selector '#visitModal.show form[data-visit-form-initialized="true"]'
    assert_equal '2026-10-31', find('#visit_entry_date').value
    choose_visit_country('Germany')
    fill_in 'visit_entry_date', with: Date.new(2026, 10, 10)
    fill_in 'visit_exit_date', with: Date.new(2026, 10, 15)
    assert_selector '[data-visit-conflict]', text: /Germany.*30 Oct 2026/
    assert_no_selector '[data-visit-outcome].is-ok'
    find('#saveVisitButton').click
    assert_selector '[data-visit-errors]', text: /Germany/
    fill_in 'visit_entry_date', with: Date.new(2026, 10, 31)
    fill_in 'visit_exit_date', with: Date.new(2026, 12, 15)
    assert_selector '[data-departure-overstay]', text: /window: 16/
    assert_no_selector '[data-visit-conflict], [data-visit-errors]'
    find('#saveVisitButton').click
    assert_selector '.trips-group-ongoing .trip-days', text: /106 of 90/
    assert_selector '.calendar-sidebar-status', text: /105.*window: 15/m
    assert_equal 2, person.visits.count
  end

  test 'a long draft distinguishes the window excess from days over during the trip' do
    people(:sally_person).visits.delete_all
    user_login
    find('[data-action="add-visit"]', match: :first).click
    assert_selector '#visitModal.show form[data-visit-form-initialized="true"]'
    fill_in 'visit_entry_date', with: Date.new(2026, 1, 1)
    fill_in 'visit_exit_date', with: Date.new(2026, 8, 2)
    choose_visit_country('Germany')
    assert_selector '[data-departure-overstay]', text: /window: 90/
    assert_selector '[data-trip-overstay]', text: /124 .*1 Apr 2026/
  end
end
