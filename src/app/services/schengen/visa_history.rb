# frozen_string_literal: true

module Schengen
  # Request-local visa lookups and entry counts, shared by Trips and Calendar.
  # Never memoize these derived values on a persistent Active Record instance.
  class VisaHistory
    def initialize(person, preview: nil, replacing_id: nil)
      @preview = preview
      @replacing_id = replacing_id
      @person = person
      @visa_by_date = {}
    end

    def visa_for_date(date)
      return nil unless date

      @visa_by_date.fetch(date) do
        finish = visas.bsearch_index { |visa| visa.start_date > date } || visas.length
        @visa_by_date[date] = if finish.zero? || @maximum_end_dates[finish - 1] < date
                                nil
                              else
                                # Normally the last candidate wins immediately.
                                # Retain correct precedence for legacy overlaps.
                                (finish - 1).downto(0).lazy.map { |i| visas[i] }.find { |visa| visa.end_date >= date }
                              end
      end
    end

    def recorded?
      visas.any?
    end

    # No record means coverage is unknown. Use the same inclusive, indexed
    # lookup as Calendar, even across consecutive or overlapping records.
    def uncovered_days(visit)
      return 0 unless visit.schengen_membership_entry_date
      return unless visit.exit_date && recorded?

      (visit.schengen_membership_entry_date..visit.exit_date).count { |date| visa_for_date(date).nil? }
    end

    def first_gap(visit)
      dates = visit.schengen_membership_entry_date..visit.exit_date
      first = dates.find { |date| !visa_for_date(date) }
      return unless first

      covered = (first..visit.exit_date).find { |date| visa_for_date(date) }
      first..(covered ? covered - 1 : visit.exit_date)
    end

    def entry_count_for(visit)
      build_entries
      @visit_entries.fetch(visit.id, 0)
    end

    def entry_count_on(date, visa)
      build_entries
      timeline = @day_entries.fetch(visa.id, [])
      timeline.bsearch_index { |entry_date| entry_date > date } || timeline.length
    end

    private

    def visas
      @visas ||= begin
        records = @person.visas.schengen.order(:id).to_a
        maximum = nil
        @maximum_end_dates = records.map do |visa|
          maximum = [maximum, visa.end_date].compact.max
        end
        records
      end
    end

    # Apply the same draft as the day preview, retaining older entries outside
    # the calendar window that still count against a limited-entry visa.
    def visits_for_entries
      visits = @person.visits.includes(:country)
      visits = visits.where.not(id: @replacing_id) if @replacing_id
      return visits unless @preview

      Visit.with_preview(visits.to_a, @preview, @replacing_id)
    end

    def build_entries
      return if @visit_entries

      @visit_entries, @day_entries = {}, {}
      previous = nil
      visits_for_entries.each do |visit|
        # A change in visa coverage never creates a border crossing. Include
        # uncovered and outside stops when deciding whether travel continued.
        prior = previous
        previous = visit
        next unless visit.schengen_membership_entry_date

        date = visit.schengen_membership_entry_date
        entering = !prior&.schengen_membership_entry_date || date - prior.exit_date > 1
        visa = visa_for_date(date)
        next unless visa

        timeline = (@day_entries[visa.id] ||= [])
        timeline << date if entering
        @visit_entries[visit.id] = timeline.length
      end
    end
  end
end
