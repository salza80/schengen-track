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
      return 0 unless visit.schengen?
      return unless visit.exit_date && recorded?

      (visit.schengen_entry_date..visit.exit_date).count { |date| visa_for_date(date).nil? }
    end

    def first_gap(visit)
      dates = visit.schengen_entry_date..visit.exit_date
      first = dates.find { |date| !visa_for_date(date) }
      return unless first

      covered = (first..visit.exit_date).find { |date| visa_for_date(date) }
      first..(covered ? covered - 1 : visit.exit_date)
    end

    def entry_count_for(visit)
      build_entries
      @visit_entries.fetch(visit.id) { visit.schengen? ? 1 : 0 }
    end

    def entry_count_on(date, visa)
      build_entries
      timeline = @day_entries.fetch(visa.id, [])
      finish = timeline.bsearch_index { |entry_date, _count| entry_date > date } || timeline.length
      finish.zero? ? 0 : timeline[finish - 1][1]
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

      (visits.to_a + [@preview]).sort_by { |visit| [visit.entry_date, visit.exit_date, visit.id || 0] }
    end

    def build_entries
      return if @visit_entries

      @visit_entries, @day_entries = {}, {}
      records_by_visa = Hash.new { |hash, key| hash[key] = [] }
      visits_for_entries.each do |visit|
        visa = visa_for_date(visit.visa_check_date)
        unless visa
          @visit_entries[visit.id] = visit.schengen? ? 1 : 0
          next
        end
        key = visa.id
        records_by_visa[key] << visit
      end

      records_by_visa.each { |key, records| build_visit_entries(key, records) }
    end

    def build_visit_entries(key, records)
      count, previous = 0, nil
      records.chunk(&:entry_date).each do |_date, group|
        before_group = previous
        group.each do |visit|
          count += entry_contribution(visit, previous)
          if visit.schengen?
            (@day_entries[key] ||= []) << [visit.schengen_entry_date, count]
          end
          previous = visit
        end
        # The model includes every other record on the current entry date,
        # then appends the current visit. Adjust just its two neighbors rather
        # than rescanning the group for every same-day border record.
        group.each_with_index do |visit, index|
          prior = index.zero? ? before_group : group[index - 1]
          following = group[index + 1]
          without = count - entry_contribution(visit, prior)
          without += entry_contribution(following, prior) - entry_contribution(following, visit) if following
          last_other = index == group.length - 1 ? prior : group.last
          @visit_entries[visit.id] = without + entry_contribution(visit, last_other)
        end
      end
    end

    def entry_contribution(visit, previous)
      return 0 unless visit&.schengen?

      !previous || !previous.schengen? || visit.schengen_entry_date - previous.exit_date > 1 ? 1 : 0
    end
  end
end
