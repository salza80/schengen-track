# frozen_string_literal: true

module CalculatorVisits
  extend ActiveSupport::Concern

  included do
    before_action :record_guest_planner_activity, only: %i[index edit create update destroy update_passport make_primary set_current]
  end

  private

  def record_guest_planner_activity
    return if public_static_page? || request.head?
    return if request.get? && (!request.format.html? || request.headers['Sec-Purpose'].to_s.include?('prefetch'))

    current_user_or_guest_user&.record_guest_activity
  end

  # Keep the supported presentation window without deleting stored history.
  # DraftPerson's empty collection must stay free of Active Record/schema work.
  def calculator_visits
    return current_person.visits unless current_person.persisted?

    @calculator_visits ||= current_person.visits.where(
      'entry_date >= :past AND (exit_date IS NULL OR exit_date <= :future)',
      past: Date.today - 20.years, future: Date.today + 20.years
    )
  end
end
