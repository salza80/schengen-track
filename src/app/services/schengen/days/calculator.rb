require 'delegate'

module Schengen
  module Days
    # calculates schengen days and continious days in schengen area
   
    class Calculator
      class SpanTooLarge < ArgumentError; end
      # Date subtraction returns days: allow the ±20-year window plus forecast.
      MAX_CALCULATION_DAYS = 40 * 366 + 190
      
      attr_reader :next_entry_days
      def initialize(person, visits: nil, visa_history: nil)
        @person = person
        source = visits || @person.visits
        source = source.includes(:country) if source.is_a?(ActiveRecord::Relation)
        @visits = source.to_a
        @calculated_days={}
        @schengen_day_flags = []
        @schengen_overstay_dates = []
        @next_entry_days=[]
        @freedom_of_movement = @person.freedom_of_movement?
        @track_visas = @person.visa_tracking?
        @visa_history = visa_history || VisaHistory.new(@person) if @track_visas
        generate_days
      end

      def find_visit(id)
        @visits.each do |visit|
          return visit if visit.id == id
        end
        nil
      end

      def find_by_date(date)
         a = @calculated_days[date]
        if a
          return a
        end
      end

      def schengen_overstay?
        @schengen_overstay_dates.any?
      end

      # Each date appears once, including shared travel days.
      def total_overstay_days
        @schengen_overstay_dates.size
      end

      def peak_window_excess_days
        @schengen_overstay_dates.reduce(0) do |peak, date|
          [peak, @calculated_days.fetch(date).overstay_days].max
        end
      end

      def trip_overstay(visit, today: Time.zone.today)
        first = visit.schengen_entry_date
        return unless first && visit.exit_date

        dates = @schengen_overstay_dates
        start = dates.bsearch_index { |date| date >= first }
        return unless start && dates[start] <= visit.exit_date

        finish = dates.bsearch_index { |date| date > visit.exit_date } || dates.length
        future = dates.bsearch_index { |date| date > today } || dates.length
        { first: dates[start], total: finish - start, forecast: finish - future.clamp(start, finish) }
      end

      def recent_schengen_overstay?(before:)
        cutoff = before.prev_year
        overstay_on = @schengen_overstay_dates.bsearch { |date| date >= cutoff }
        !overstay_on.nil? && overstay_on < before
      end

      def next_entry_after_recent_overstay?
        @next_entry_days.any? { |day| recent_schengen_overstay?(before: day.the_date) }
      end

      def total_schengen_days
        calculated_days.reduce(0){|sum,sd| sum += sd.schengen_day_int }
      end

      def calculated_days
        @calculated_days.values
      end  

      def calc_type_desc
        "90 days in last 180 days (rolling 180 days)"
      end

      # Length of a hypothetical stay starting on date, including arrival.
      # Only recorded days before arrival can consume or release its allowance.
      def maximum_stay_from(date)
        return nil if @freedom_of_movement
        day = find_by_date(date)
        return 90 unless day

        used = day.schengen_days_count - day.schengen_day_int
        historical_index = (date - begin_date).to_i - 180
        90.times do |offset|
          expiring_index = historical_index + offset
          used -= @schengen_day_flags[expiring_index] if offset.positive? && expiring_index >= 0
          used += 1
          return offset if used > 90
        end
        90
      end
      private
      def too_many_days?
        # The web calculator supplies its supported date window without purging history.
        end_date - begin_date > MAX_CALCULATION_DAYS
      end

      def begin_date
        @visits.first.entry_date
      end

      def end_date
        # Always calculate through today or 190 days after last visit, whichever is later
        # This ensures status summary always has today's data
        [Time.zone.today, @visits.last.exit_date + 190.days].max
      end

      def generate_days
        return unless @person
        @calculated_days = {}
        return if @visits.empty?
        raise SpanTooLarge, 'Calculation span exceeds the supported day limit' if too_many_days?

        v = 0    
        i = 0
        begin_date.upto(end_date) do | date |
          visit =  @visits[v]
          sd = SchengenDay.new(date, freedom_of_movement: @freedom_of_movement)

          #set the country/s
          unless visit.nil?
            sd.set_country(visit)
            loop do
              break if visit.nil? || date < visit.exit_date
                v +=1
                visit = @visits[v]
                sd.set_country(visit)
            end
          end

          @calculated_days[sd.the_date]=sd
          @schengen_day_flags << sd.schengen_day_int
          
          # Only annotate days when the traveller tracks visa records
          if @track_visas && (!sd.schengen? || sd.schengen_member_day?)
            sd.user_requires_visa = true
            if sd.schengen_member_day?
              # Find visa for this date
              sd.visa = find_visa_for_date(sd.the_date)
              sd.visa_recorded = @visa_history.recorded?
              if sd.visa
                sd.visa_entries_allowed = sd.visa.entry_limit
                sd.visa_entry_count = calc_visa_entry_count(sd.the_date, sd.visa)
              end
            end
          end
          
          unless @freedom_of_movement
            sd.schengen_days_count=calc_schengen_day_new_count(sd,i)
            @schengen_overstay_dates << date if sd.overstay?
          end
          i+=1
          # Break early only if we've passed today AND no more visits with 0 Schengen days
          break if visit.nil? && sd.schengen_days_count == 0 && date > Time.zone.today
        end
       calc_max_remaining_days
      end

      def calc_schengen_day_new_count(sd,i)
        if i == 0
          return sd.schengen_day_int
        end
        prev_sd = @calculated_days[sd.the_date - 1]
        count = prev_sd.schengen_days_count + sd.schengen_day_int
        if i >= 180
          count -= @calculated_days[sd.the_date - 180].schengen_day_int
        end
        count
      end

      def calc_max_remaining_days
        return if @freedom_of_movement

        last_entry_found = false
        following = nil
        @calculated_days.values.reverse_each do |day|
          # An occupied day is already counted; its remaining days start tomorrow.
          arrival = day.schengen? ? day.the_date + 1 : day.the_date
          day.max_remaining_days = maximum_stay_from(arrival)
          if following
            changed = following.max_remaining_days != day.max_remaining_days
            entry_option = !last_entry_found && following.max_remaining_days.positive? && (changed || day.schengen?)
            if entry_option
              @next_entry_days.unshift(following)
            end
          end
          last_entry_found = true if day.schengen?
          following = day
        end
      end

      def find_visa_for_date(date)
        return nil unless @track_visas
        @visa_history.visa_for_date(date)
      end

      def calc_visa_entry_count(current_date, visa)
        return nil unless visa
        @visa_history.entry_count_on(current_date, visa)
      end

    end

    class SchengenDay
        attr_accessor :the_date, :entered_country, :stayed_country, :exited_country,  :schengen_days_count, :max_remaining_days, :notes, :visa_recorded, :visa, :visa_entry_count, :visa_entries_allowed, :user_requires_visa

        def initialize(date, freedom_of_movement: false)
          @the_date = date
          @freedom_of_movement = freedom_of_movement
          @user_requires_visa = false
          @schengen_member_day = false
          @schengen_days_count = 0
        end

        def freedom_of_movement?
          @freedom_of_movement
        end

        def set_country(visit)
          return unless visit && @the_date.between?(visit.entry_date, visit.exit_date)

          # The calendar only retains a couple of display countries. A later
          # same-day stop in a member country must still receive its visa check.
          member_visit = visit.country.schengen?(@the_date)
          @schengen_member_day ||= member_visit
          t = true
          if @the_date == visit.entry_date
             if !counts_on?(entered_country) || (member_visit && !entered_country.schengen?(@the_date))
               @entered_country = visit.country
             end
             t=false
          end
          if @the_date == visit.exit_date
             @exited_country = visit.country if exited_country.nil? 
             t=false
          end
          if t
             @stayed_country = visit.country
          end
        end
        def hasCountry?
          @entered_country || @exited_country || @stayed_country
        end

        def country_desc
          stayed_country.name if stayed_country
        end

        def overstay_days
          overstay? ? schengen_days_count - 90 : 0
        end

        def schengen?
          counts_on?(entered_country) || counts_on?(stayed_country) || counts_on?(exited_country)
        end

        def schengen_member_day?
          @schengen_member_day
        end

        def schengen_day_int 
          schengen? ? 1 : 0
        end

        def overstay?
          schengen_days_count.to_i > 90 && !!schengen?
        end

        def danger?
          overstay?
        end

        def schengen_days_for_visit(v)
          return schengen_days_count  if v.entry_date == v.exit_date
          return schengen_days_count if !from_non_to_schengen?
          return schengen_days_count - 1
        end

        def entered_schengen?
          return false unless entered_country
          return false unless counts_on?(entered_country)
          return false if exited_country == entered_country
          return true unless exited_country
          return !counts_on?(exited_country)
        end

        def exited_schengen?
          return false unless exited_country
          return false unless counts_on?(exited_country)
          return false if exited_country == entered_country
          return true unless entered_country
          return !counts_on?(entered_country)
        end

        def user_requires_visa?
          @user_requires_visa == true
        end

        def visa_valid?
          return true unless user_requires_visa?
          return false if schengen? && visa.nil?
          return true unless visa
          the_date.between?(visa.start_date, visa.end_date)
        end

        def visa_entry_valid?
          return true unless visa_entries_allowed
          return true if visa_entries_allowed == 0  # Unlimited
          visa_entry_count <= visa_entries_allowed
        end

        def missing_visa?
          user_requires_visa? && schengen? && visa.nil?
        end

        def visa_warning?
          return false unless user_requires_visa?
          !visa_valid? || !visa_entry_valid?
        end

        def has_limited_entries?
          visa_entries_allowed && visa_entries_allowed > 0
        end

        private
        def counts_on?(country)
          return false unless country

          # Free-movement profiles still display actual Schengen travel days
          # without participating in the rolling allowance.
          return country.schengen?(the_date) if freedom_of_movement?

          country.counts_toward_90_180?(the_date)
        end

        def from_non_to_schengen?
          return false if stayed_country
          return false unless entered_country && exited_country
          return false if counts_on?(exited_country)
          counts_on?(entered_country)
        end
    end
  end
end


   
