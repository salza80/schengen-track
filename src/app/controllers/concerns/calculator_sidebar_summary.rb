module CalculatorSidebarSummary
  extend ActiveSupport::Concern

  private

  def setup_sidebar_data(calc)
    @days = calc.calculated_days
    today = Time.zone.today
    options = Array(calc.next_entry_days)
    @next_entry_days = options.drop_while { |day| day.the_date < today }
    if options.first && options.first.the_date < today
      current = @days.find { |day| day.the_date == today }
      if current && current.max_remaining_days.positive? && @next_entry_days.first != current
        @next_entry_days.unshift(current)
      end
    end
    @next_entry_after_recent_overstay = @next_entry_days.any? { |day| calc.recent_schengen_overstay?(before: day.the_date) }
    calculate_status_summary_for_visits
  end

  def calculate_status_summary_for_visits
    return if current_person.freedom_of_movement? || @days.blank?

    today = Time.zone.today
    today_day = @days.find { |d| d.the_date == today }
    unless today_day
      # Future-only plans do not consume today's allowance.
      @status_summary = { current_days: 0, max_days: 90, remaining_days: 90, status: 'safe', last_calculated_date: today }
      return
    end

    @status_summary = {
      current_days: today_day.schengen_days_count || 0,
      max_days: 90,
      remaining_days: [90 - (today_day.schengen_days_count || 0), 0].max,
      status: if today_day.overstay?
                'overstay'
              elsif (today_day.schengen_days_count || 0) >= 80
                'warning'
              else
                'safe'
              end,
      last_calculated_date: today_day.the_date
    }

    if current_person.visa_tracking? && today_day.schengen_member_day?
      if today_day.respond_to?(:visa_valid?) && today_day.respond_to?(:visa_entry_valid?)
        if today_day.visa.nil?
          @status_summary[:visa_status] = 'warning'
          @status_summary[:visa_issue_type] = today_day.visa_recorded ? 'outside_visa' : 'no_visa'
        elsif !today_day.visa_entry_valid?
          @status_summary[:visa_status] = 'warning'
          @status_summary[:visa_issue_type] = 'entry_limit_exceeded'
        elsif !today_day.visa_valid?
          @status_summary[:visa_status] = 'warning'
        else
          @status_summary[:visa_status] = 'ok'
        end

        if today_day.respond_to?(:has_limited_entries?) && today_day.has_limited_entries?
          @status_summary[:visa_entries_display] = "#{today_day.visa_entry_count}/#{today_day.visa_entries_allowed}"
          if today_day.respond_to?(:visa_entry_count) && today_day.respond_to?(:visa_entries_allowed)
            @status_summary[:visa_entries_exceeded] = today_day.visa_entry_count > today_day.visa_entries_allowed
          end
        end
      end
    end
  end
end
