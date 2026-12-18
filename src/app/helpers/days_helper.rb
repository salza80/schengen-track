# frozen_string_literal: true

# Helper methods for days calendar view
module DaysHelper
  def planner_status_date(date, format: :long)
    return t('common.as_of_today') if date.nil? || date == Time.zone.today

    t('common.as_of_date', date: l(date, format: format))
  end

  def day_country_name(day)
    return day.stayed_country.name if day.stayed_country

    if day.entered_country && day.exited_country
      if day.entered_country == day.exited_country
        return t('days.country_labels.same_day_trip', country: day.entered_country.name)
      end

      return t('days.country_labels.country_change', entered_country: day.entered_country.name,
               exited_country: day.exited_country.name)
    end

    (day.entered_country || day.exited_country)&.name || t('days.legend_outside')
  end

  # Concise, localized accessible name for a calendar day cell (#299).
  # Keeps ordinary empty dates short while announcing trip, rolling count, overstay, and visa status.
  def day_cell_aria_label(day)
    parts = [l(day.the_date, format: :long)]
    tracked = day.hasCountry? || day.schengen_days_count.to_i.positive? || day.overstay_days.positive?
    visa_issue = day.respond_to?(:user_requires_visa?) && day.user_requires_visa? && day.schengen? &&
                 (day.visa.nil? || !day.visa_valid? || (day.has_limited_entries? && !day.visa_entry_valid?))

    return parts.first unless tracked || visa_issue

    parts << day_country_name(day) if day.hasCountry?

    if !day.freedom_of_movement? && day.schengen_days_count
      parts << t('days.tooltip.days_used', count: day.schengen_days_count, default: "Days used: #{day.schengen_days_count}/90")
    end

    if day.overstay_days.positive?
      parts << t('days.tooltip.overstay', count: day.overstay_days)
    end

    if day.respond_to?(:user_requires_visa?) && day.user_requires_visa? && day.schengen?
      if day.visa.nil?
        parts << t(day.visa_recorded ? 'days.tooltip.outside_visa' : 'days.tooltip.no_visa')
      elsif !day.visa_valid?
        parts << t('days.tooltip.outside_visa')
      elsif day.has_limited_entries?
        parts << if day.visa_entry_valid?
                   t('days.tooltip.entries', count: day.visa_entry_count, total: day.visa_entries_allowed)
                 else
                   t('days.tooltip.entries_exceeded', count: day.visa_entry_count, total: day.visa_entries_allowed)
                 end
      end
    end

    parts.join('. ')
  end

  # Returns CSS class for day cell based on status
  def day_cell_class(day)
    # Check for critical violations first
    return 'overstay' if day.danger?
    return 'visa-warning' if day.respond_to?(:visa_warning?) && day.visa_warning?

    return 'in-schengen-safe' if day.schengen?
    return 'outside-schengen' if day.hasCountry?

    'no-travel'
  end

  # Generates tooltip text for day cell
  def day_tooltip(day, prior_overstay: false)
    parts = []

    parts << content_tag(:strong, day_country_name(day)) if day.hasCountry?

    if day.freedom_of_movement?
      parts << t('days.tooltip.no_schengen_limit')
      return safe_join(parts, tag.br)
    end
    
    # Visa information (if applicable)
    if day.respond_to?(:user_requires_visa?) && day.user_requires_visa?
      if day.schengen?
        if day.visa.nil?
          parts << content_tag(:span, "⚠️ #{t(day.visa_recorded ? 'days.tooltip.outside_visa' : 'days.tooltip.no_visa')}", class: 'text-warning-emphasis')
        elsif !day.visa_valid?
          parts << content_tag(:span, "⚠️ #{t('days.tooltip.outside_visa')}", class: 'text-warning-emphasis')
        else
          parts << content_tag(:span, t('days.tooltip.valid_visa'), class: 'text-muted')
          if day.has_limited_entries?
            if day.visa_entry_valid?
              parts << t('days.tooltip.entries', count: day.visa_entry_count, total: day.visa_entries_allowed)
            else
              parts << content_tag(:span, "⚠️ #{t('days.tooltip.entries_exceeded', count: day.visa_entry_count, total: day.visa_entries_allowed)}", class: 'text-warning-emphasis')
            end
          end
        end
      end
    end
    
    # Schengen day count
    if day.schengen_days_count
      parts << t('days.tooltip.days_used', count: day.schengen_days_count, default: "Days used: #{day.schengen_days_count}/90")
    else
      # No calculation yet - show 0 days used for Schengen countries
      parts << t('days.tooltip.days_used', count: 0, default: "Days used: 0/90") if day.schengen?
    end
    
    # Show max remaining days
    remaining_days = day.max_remaining_days || (day.schengen? ? 90 : nil)
    if remaining_days&.positive? && day.the_date
      exit_date = l(day.the_date + remaining_days - (day.schengen? ? 0 : 1), format: :long)
      exit_date_span = content_tag(:span, exit_date, style: 'white-space: nowrap;')
      parts << t('days.tooltip.can_stay_html', days: remaining_days, date: exit_date_span).html_safe
      parts << t('days.reentry_caution') if prior_overstay
    end

    warnings = day_warnings(day)
    parts << content_tag(:span, "⚠️ #{warnings[:overstay]}", class: 'text-danger') if warnings[:overstay]

    safe_join(parts, tag.br)
  end

  # Shared presentation for calendar tooltips and the editable visit's entry date.
  def trip_overstay_text(stats)
    return unless stats

    t('planner.trip_over', total: stats[:total], forecast: stats[:forecast], first: l(stats[:first], format: :travel))
  end

  def day_warnings(day)
    return {} unless day

    {
      overstay: (t('days.tooltip.overstay', count: day.overstay_days) if day.overstay_days.positive?)
    }.compact
  end

  # Returns Bootstrap text color class for status
  def status_text_class(status)
    case status.to_s
    when 'safe' then 'success'
    when 'warning' then 'warning'
    when 'overstay' then 'danger'
    else 'info'
    end
  end

  # Returns Bootstrap badge class for status
  def status_badge_class(status)
    case status.to_s
    when 'safe' then 'text-bg-success'
    when 'warning' then 'text-bg-warning'
    when 'overstay' then 'text-bg-danger'
    else 'text-bg-info'
    end
  end

  # Checks if a day is today
  def is_today?(day)
    day && day.the_date == Time.zone.today
  end

  def status_summary_display(summary, person)
    used_days = summary ? summary[:current_days].to_i : 0
    max_days = summary ? summary[:max_days].to_i : 90
    status = summary&.dig(:status)
    fill_pct = max_days.positive? ? [[(used_days.to_f / max_days * 100).round, 0].max, 100].min : 0
    fill_state = status == 'overstay' ? 'is-overstay' : (status == 'warning' ? 'is-warning' : nil)
    visa_issue = person.visa_tracking? && summary && summary[:visa_status].present? && summary[:visa_status] != 'ok'
    visa_label = case summary&.dig(:visa_issue_type)
                 when 'entry_limit_exceeded' then t('days.entry_limit_exceeded')
                 when 'no_visa' then t('days.tooltip.no_visa')
                 else t('days.tooltip.outside_visa')
                 end

    {
      used_days: used_days,
      max_days: max_days,
      fill_pct: fill_pct,
      fill_state: fill_state,
      visa_issue: visa_issue,
      visa_label: visa_label
    }
  end

  def jump_to_today_path
    if @public_calculator_page
      calculator_days_path(locale: I18n.locale)
    else
      today = Time.zone.today
      calculator_days_path(year: today.year, month: today.month, day: today.day, locale: I18n.locale)
    end
  end
end
