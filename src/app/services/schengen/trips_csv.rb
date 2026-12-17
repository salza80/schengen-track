# frozen_string_literal: true

require 'csv'

module Schengen
  # The calculator supplies the same decorated visits as the Trips table.
  # Keep numeric cells blank when a check does not apply or its result is unknown.
  class TripsCsv
    TRIP = ['Country', 'Entry Date', 'Exit Date', 'Trip Days'].freeze
    ALLOWANCE = ['Schengen Days Used', 'Days Remaining', 'Days Over Limit', '90/180 Status at Departure',
                 'Trip Overstay Days', 'First Overstay Date'].freeze
    VISA = ['Visa Recorded on Entry', 'Entries Used', 'Entries Allowed', 'Days Outside Visa Dates'].freeze

    def initialize(person)
      @allowance = !person.freedom_of_movement?
      @tracking = person.visa_tracking?
    end

    def generate(visits)
      headers = TRIP.dup
      headers.concat(ALLOWANCE) if @allowance
      headers.concat(VISA) if @tracking

      CSV.generate do |csv|
        csv << headers
        visits.each do |visit|
          row = [visit.country.name, visit.entry_date.iso8601, visit.exit_date&.iso8601, visit.no_days]
          row.concat(allowance_fields(visit)) if @allowance
          row.concat(visa_fields(visit)) if @tracking
          csv << row
        end
      end
    end

    private

    def allowance_fields(visit)
      return [nil, nil, nil, 'Not counted', nil, nil] unless visit.schengen?

      overstay = visit.trip_overstay
      [visit.schengen_days, visit.schengen_days_remaining, visit.schengen_overstay_days,
       visit.schengen_overstay? ? 'Over limit' : 'Within limit',
       overstay ? overstay.fetch(:total) : 0, overstay&.fetch(:first)&.iso8601]
    end

    def visa_fields(visit)
      return Array.new(VISA.length) unless visit.schengen_membership_entry_date

      limit = visit.visa_entries_allowed
      [visit.visa_exists? ? 'Yes' : 'No', limit && visit.visa_entry_count,
       limit == 0 ? 'Unlimited' : limit, visit.visa_date_overstay_days]
    end
  end
end
