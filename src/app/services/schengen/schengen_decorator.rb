module Schengen
  class SchengenDecorator < SimpleDelegator

    def initialize(visit, visa_history: nil)
      super(visit)
      @visa_history = visa_history
    end

    def schengen_visa
      visa_history&.visa_for_date(visa_check_date) if schengen?
    end

    def visa_exists?
      !schengen_visa.nil?
    end

    def visa_entries_allowed
      schengen_visa&.no_entries
    end

    attr_accessor :schengen_days, :trip_overstay
    attr_accessor :schengen_days_exclude_shared_entry

    def schengen_days_remaining
      return if schengen_days.nil? || person.freedom_of_movement?

      [90 - schengen_days, 0].max
    end

    def schengen_overstay?
      schengen_days.nil? || schengen_overstay_days.positive?
    end

    # number of days over the 90 day limit
    def schengen_overstay_days
      return nil unless schengen_days
      return 0 unless country.schengen?(exit_date)
      [schengen_days - 90, 0].max
    end

    def visa_history
      return @visa_history if @visa_history

      @visa_history = VisaHistory.new(person) if person.visa_tracking?
    end

    def visa_date_overstay_days
      return @uncovered if defined?(@uncovered)

      @uncovered = visa_history&.uncovered_days(self)
    end

    def visa_date_overstay?
      visa_date_overstay_days.to_i.positive?
    end

    def visa_overstay?
      visa_date_overstay? || visa_entry_overstay?
    end

    def visa_overstay_days
      visa_entry_overstay? ? schengen_duration : visa_date_overstay_days
    end

    def visa_entry_overstay?
      visa_exists? && visa_entries_allowed.positive? && visa_entry_count > visa_entries_allowed
    end

    # number of visits on current visa
    def visa_entry_count
      @visa_history ? @visa_history.entry_count_for(self) : __getobj__.visa_entry_count
    end
  end
end
