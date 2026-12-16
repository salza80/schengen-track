class DaysController < ApplicationController
  include GuestCalculatorAbuseControl
  include CalculatorVisits
  include CalculatorIndexCache
  include CalculatorSidebarSummary
  before_action :require_saved_passport
  before_action :limit_guest_reads!, only: :index
  before_action :set_private_calculator_cache, except: :index
  
  # GET /days and /my/days
  def index
    @calendar_calculator = Schengen::Days::Calculator.new(current_person, visits: calculator_visits)
    setup_sidebar_data(@calendar_calculator)
    setup_calendar_view_infinite
    
    set_days_meta_tags

    respond_to do |format|
      format.html
      format.json do
        render json: {
          html: render_to_string(partial: 'days/content', formats: [:html]),
          csrf_token: form_authenticity_token
        }
      end
    end
  end

  private
  
  def setup_calendar_view_infinite
    min_year = Date.today.year - 20
    max_year = Date.today.year + 20
    
    default_calendar_date = Time.zone.today
    requested_year = (params[:year] || default_calendar_date.year).to_i
    
    # If requested year is outside ±20 year range, redirect to closest valid year
    if requested_year < min_year || requested_year > max_year
      closest_year = requested_year.clamp(min_year, max_year)
      redirect_params = { locale: I18n.locale, year: closest_year }
      redirect_params[:month] = params[:month] if params[:month].present?
      redirect_to calculator_days_path(**redirect_params, only_path: true), allow_other_host: false
      return
    end
    
    @selected_year = requested_year
    
    # Only scroll when an explicit month/day target is requested (e.g. "Go to Today",
    # clicking a trip row, or deep-linking to a date). Browsing years stays at the top.
    @scroll_to_month = params[:month].present? ? params[:month].to_i : nil
    
    # Set specific day for scrolling and highlighting
    @scroll_to_day = if params[:day].present?
                       params[:day].to_i
                     end
    
    # Only show prev/next year buttons if within ±20 year range
    @prev_year = @selected_year - 1 if @selected_year > min_year
    @next_year = @selected_year + 1 if @selected_year < max_year
    
    # Filter days for this year (if any exist)
    year_days = @days.select { |d| d.the_date.year == @selected_year }
    
    # Calculate year summary
    @year_summary = calculate_year_summary(year_days, @selected_year)
    if current_person.persisted? && year_days.any?(&:missing_visa?)
      @visa_settings_path = edit_person_path(current_person, locale: I18n.locale, anchor: 'person_visa_tracking_enabled')
    end
    
    # Format months (will create empty clickable days for months without data)
    @calendar_months = format_calendar_data(year_days, @selected_year)
  end
  
  def calculate_year_summary(year_days, year)
    visits_in_year = calculator_visits.where(
      '(entry_date >= ? AND entry_date <= ?) OR (exit_date >= ? AND exit_date <= ?) OR (entry_date <= ? AND exit_date >= ?)',
      Date.new(year, 1, 1), Date.new(year, 12, 31),
      Date.new(year, 1, 1), Date.new(year, 12, 31),
      Date.new(year, 1, 1), Date.new(year, 12, 31)
    ).count
    
    # Count schengen days in this year
    schengen_days = year_days.count { |d| d.schengen? }
    
    # Get max schengen count in this year
    max_count = year_days.map(&:schengen_days_count).compact.max || 0
    
    {
      visits_count: visits_in_year,
      schengen_days: schengen_days,
      max_schengen_count: max_count
    }
  end
  
  def format_calendar_data(year_days, year)
    months = []
    
    # Generate all 12 months for the year
    (1..12).each do |month_num|
      month_start = Date.new(year, month_num, 1)
      month_end = month_start.end_of_month
      
      # Get days for this month
      month_days = year_days.select { |d| d.the_date.month == month_num }
      
      # Build week structure
      weeks = build_weeks(month_start, month_end, month_days)
      
      months << {
        month: month_num,
        year: year,
        month_name: localized_month_name(month_start),
        weeks: weeks
      }
    end
    
    months
  end

  def localized_month_name(date)
    I18n.l(date, format: :month_year)
  rescue I18n::MissingTranslationData
    date.strftime('%B %Y')
  end
  
  def build_weeks(month_start, month_end, month_days)
    weeks = []
    current_week = []
    
    # Pad start of month (empty cells before 1st)
    start_wday = month_start.wday # 0 = Sunday
    current_week = Array.new(start_wday, nil)
    
    # Fill in days
    month_start.upto(month_end) do |date|
      day_data = month_days.find { |d| d.the_date == date }
      
      # If no visit data exists for this date, create an empty SchengenDay object
      # so the cell is still clickable for adding new visits
      if day_data.nil?
        day_data = Schengen::Days::SchengenDay.new(date, freedom_of_movement: current_person.freedom_of_movement?)
      end
      
      current_week << day_data
      
      # Complete week (7 days)
      if current_week.length == 7
        weeks << current_week
        current_week = []
      end
    end
    
    # Pad end of last week
    if current_week.any?
      current_week += Array.new(7 - current_week.length, nil)
      weeks << current_week
    end
    
    weeks
  end
  
  def set_days_meta_tags
    @meta_title = I18n.t('days.page_title') + ' | ' + I18n.t('common.schengen_calculator')
    @meta_description = I18n.t('days.meta_description', default: I18n.t('default_description'))
    @og_type = 'website'
    @og_url = "https://#{request.host_with_port}#{seo_canonical_path}"
    image_path = view_context.asset_path('og-card.png')
    @og_image = "https://#{request.host_with_port}#{image_path}"
    @og_site_name = I18n.t('common.schengen_calculator')
    
  end
  
end
