class VisitsController < ApplicationController
  include CalculatorVisits
  include CalculatorIndexCache
  include CalculatorSidebarSummary
  before_action :require_saved_passport
  before_action :set_private_calculator_cache, except: :index
  before_action :require_html_or_json!, only: [:create, :update, :destroy]
  include GuestCalculatorAbuseControl
  before_action :limit_guest_reads!, only: [:index, :for_date, :max_stay_info]
  
  before_action :require_calculator_record_account!, only: [:show, :edit, :update, :destroy]
  before_action :set_visit, only: [:show, :edit, :update, :destroy]
  before_action :set_country_options, only: [:new, :edit, :update, :create]
  #before_action :authenticate_user!
  
  # Handle RecordNotFound errors (e.g., visit doesn't belong to current person)
  rescue_from ActiveRecord::RecordNotFound, with: :visit_not_found
  
  # GET /visits
  # GET /visits.json
  def index
    if params[:open] == 'visa' && visa_creation_available?
      return redirect_to calculator_visas_path(locale: I18n.locale, open: 'visa')
    end

    calc = Schengen::Calculator.new(current_person, visits: calculator_visits)
    @visits = calc.visits
    setup_sidebar_data(calc)
    @show_sidebar_legend = false
    
    # Set SEO meta tags for visits page
    set_visits_meta_tags
    
    respond_to do |format|
      format.html
      format.csv do
        csv = calc.to_csv
        Analytics::GoogleMeasurementProtocol.track(
          'user_csv_export',
          request: request,
          params: {
            category: 'visits',
            action: 'csv_export',
            value: 1
          }
        )
        send_data csv, filename: "schengen-trips-#{Date.current.iso8601}.csv", type: 'text/csv; charset=utf-8'
      end
    end
  end
  # GET /visits/1
  # GET /visits/1.json
  def show
  end

  # GET /visits/new
  def new
    @visit = Visit.with_default(current_person, visits: calculator_visits)
    
    # Support pre-filling dates from calendar clicks
    if params[:entry_date].present?
      @visit.entry_date = Date.parse(params[:entry_date])
      @visit.exit_date = params[:exit_date].present? ? Date.parse(params[:exit_date]) : @visit.entry_date + 1.day
    end
    
    respond_to do |format|
      format.json { render_visit_form(t('visits.add_record')) }
    end
  end

  # GET /visits/1/edit
  def edit
    respond_to do |format|
      format.json { render_visit_form(t('visits.edit_title')) }
    end
  end

  # POST /visits
  # POST /visits.json
  def create
    if anonymous_calculator?
      return render_calculator_passport_required(open_trip: true) unless calculator_passport_selected?

      result = AnonymousCalculator::FirstSave.call(
        passport: calculator_passport_record,
        record_class: Visit,
        attributes: visit_params
      )
      @visit = result.record
      establish_guest_session(result.user, result.person) if result.success?
    else
      @visit = current_person.visits.build(visit_params)
      @visit.save
    end

    if @visit.persisted?
      Analytics::GoogleMeasurementProtocol.track(
        'user_add_visit',
        request: request,
        params: {
          category: 'visits',
          action: 'add_visit',
          value: 1
        }
      )
    end

    respond_to do |format|
      if @visit.persisted?
        format.html { redirect_to calculator_visits_path, notice: 'Visit was successfully created.' }
        format.json { render json: { saved: true }, status: :created, location: @visit }
      else
        format.html { render plain: @visit.errors.full_messages.to_sentence, status: :unprocessable_entity }
        format.json do
          if request.xhr?
            render_visit_form(t('visits.add_record'), status: :unprocessable_entity)
          else
            render json: @visit.errors, status: :unprocessable_entity
          end
        end
      end
    end
  end

  # PATCH/PUT /visits/1
  # PATCH/PUT /visits/1.json
  def update
    respond_to do |format|
      if @visit.update(visit_params)
        format.html { redirect_to calculator_visits_path, notice: 'Visit was successfully updated.' }
        format.json { render json: { saved: true } }
      else
        format.html { render plain: @visit.errors.full_messages.to_sentence, status: :unprocessable_entity }
        format.json do
          if request.xhr?
            render_visit_form(t('visits.edit_title'), status: :unprocessable_entity)
          else
            render json: @visit.errors, status: :unprocessable_entity
          end
        end
      end
    end
  end

  # DELETE /visits/1
  # DELETE /visits/1.json
  def destroy
    @visit.destroy
    
    respond_to do |format|
      format.html { 
        # Try to redirect back to referer if it's from calendar page
        if request.referer.present?
          begin
            referer_uri = URI.parse(request.referer)
            
            # Only process referer if it's from our own domain (not external)
            if referer_uri.host.nil? || referer_uri.host == request.host
              referer_path = referer_uri.path
              referer_query = referer_uri.query
              
              # Check if coming from calendar page
              if referer_path.include?('/days')
                # Reconstruct the full calendar URL with query params
                redirect_url = referer_path
                redirect_url += "?#{referer_query}" if referer_query.present?
                
                # Validate it's a safe redirect
                if safe_redirect_path?(redirect_url)
                  redirect_to redirect_url, notice: 'Visit was successfully deleted.', allow_other_host: false
                  return
                end
              end
            end
          rescue URI::InvalidURIError
            # Invalid referer, fall through to default
          end
        end
        
        # Default fallback: redirect to visits list
        redirect_to calculator_visits_path(locale: I18n.locale), notice: 'Visit was successfully deleted.'
      }
      format.json { head :no_content }
    end
  end

  # GET /visits/for_date?date=YYYY-MM-DD
  # Returns all visits that include the specified date (for the calendar dialog)
  def for_date
    date = Date.parse(params[:date])
    visits = calculator_visits.find_by_date(date, date)
    
    respond_to do |format|
      format.json { 
        render json: visits.map { |v| {
          id: v.id,
          entry_date: v.entry_date,
          exit_date: v.exit_date,
          date_range_label: "#{I18n.l(v.entry_date, format: :travel)} #{t('common.to')} #{I18n.l(v.exit_date, format: :travel)}",
          country_name: v.country.name,
          country_id: v.country_id,
          schengen: v.country.schengen?(date)
        }}
      }
    end
  end
  
  # GET /visits/max_stay_info?date=YYYY-MM-DD&country_code=DE
  # Returns max stay information for a given entry date and country
  # Accepts legacy country_id as well; no country defaults to Schengen.
  def max_stay_info
    date = preview_date(params[:date])
    unless date && Visit.allowed_date_range.cover?(date)
      return render json: { show: false, validation_error: t('planner.invalid_dates') }
    end
    source = calculator_visits
    source = source.where.not(id: params[:visit_id]) if params[:visit_id].present?
    next_visit = source.where('entry_date > ?', date).order(:entry_date).first

    country = if params[:country_code].present?
                Country.find_by!(country_code: params[:country_code].to_s.upcase)
              elsif params[:country_id].present?
                Country.find(params[:country_id])
              end
    draft = visit_allowance_preview(country, date)
    counted_start = draft&.schengen_entry_date(traveller: current_person)
    preview = draft if counted_start && draft.errors.empty? && !current_person.freedom_of_movement?
    first_counted = preview ? counted_start : date
    counts_toward_allowance = country.nil? || Schengen::ShortStayRule.counts_on?(country, first_counted, traveller: current_person)
    entry_info = nil
    departure_info = nil
    remaining = nil

    if counts_toward_allowance && !current_person.freedom_of_movement?
      source = source.includes(:country) if source.is_a?(ActiveRecord::Relation)
      history = source.to_a
      records = preview ? Visit.with_preview(history, preview, params[:visit_id]) : history
      if current_person.visa_tracking?
        visa_history = Schengen::VisaHistory.new(current_person, preview: preview, replacing_id: params[:visit_id].presence)
      end
      calculator = Schengen::Days::Calculator.new(current_person, visits: records, visa_history: visa_history)
      day = calculator.find_by_date(first_counted)
      remaining = calculator.maximum_stay_from(first_counted)
      entry_visa_history = visa_history if country.nil? || country.schengen?(first_counted)
      entry_info = visit_entry_info(first_counted, day, entry_visa_history, preview)
      if first_counted != date
        entry_info[:counted_from_iso] = first_counted.iso8601
        label = country.schengen?(first_counted) ? 'visits.schengen_from' : 'visits.counted_from'
        entry_info[:counted_from] = t(label, date: I18n.l(first_counted, format: :long))
      end
      if calculator.recent_schengen_overstay?(before: first_counted)
        entry_info[:caution] = t('days.reentry_caution')
      end
      if preview
        departure = calculator.find_by_date(preview.exit_date)
        used = departure.schengen_days_count
        departure_info = {
          date: I18n.l(preview.exit_date, format: :travel),
          trip_overstay: helpers.trip_overstay_text(calculator.trip_overstay(preview)),
          window_over: (t('planner.window_over', excess: used - 90) if used > 90),
          days_used: t('days.tooltip.days_used', count: used),
          remaining: t('visits.remaining_after_visit', count: [90 - used, 0].max)
        }.merge(helpers.day_warnings(departure))
      end
    end

    exit_date = first_counted + (remaining - 1).days if remaining&.positive?
    result = { show: false, outside_schengen: !counts_toward_allowance,
               gibraltar_guidance: Schengen::ShortStayRule.gibraltar_guidance?(country, draft&.exit_date || date),
               entry_info: entry_info, departure_info: departure_info }
    result[:validation_error] = draft.errors.full_messages.first if draft&.errors&.any?
    # A later trip cannot grant days when the Schengen allowance is exhausted.
    blocked = remaining && remaining <= 0
    if !blocked && next_visit && (exit_date.nil? || exit_date >= next_visit.entry_date)
      result.merge!(show: true, max_days: (next_visit.entry_date - first_counted).to_i + 1,
                    exit_date: I18n.l(next_visit.entry_date, format: :long),
                    exit_date_iso: next_visit.entry_date.iso8601,
                    constrained: true, constraint_type: 'next_visit',
                    next_entry_date: I18n.l(next_visit.entry_date, format: :long))
    elsif exit_date
      result.merge!(show: true, max_days: remaining, exit_date: I18n.l(exit_date, format: :long),
                    exit_date_iso: exit_date.iso8601, constrained: true, constraint_type: 'schengen')
    end
    render json: result
  end

  private
    def preview_date(value)
      Date.iso8601(value) if value.is_a?(String)
    rescue Date::Error
      nil
    end

    def visit_allowance_preview(country, entry_date)
      return if params[:exit_date].blank?

      draft = Visit.new(country: country, entry_date: entry_date, exit_date: preview_date(params[:exit_date]))
      if !draft.exit_date || !Visit.allowed_date_range.cover?(draft.exit_date)
        draft.errors.add(:base, t('planner.invalid_dates'))
      else
        visits = current_person.visits
        visits = visits.where.not(id: params[:visit_id]) if params[:visit_id].present?
        draft.validate_dates(visits: visits)
      end
      draft
    end

    def visit_entry_info(date, day, visa_history, preview)
      info = { date: I18n.l(date, format: :travel), days_used: t('days.tooltip.days_used', count: day&.schengen_days_count || 0) }
        .merge(helpers.day_warnings(day))
      return info unless visa_history

      visa = visa_history.visa_for_date(date)
      outside = visa_history.uncovered_days(preview) if preview
      info[:visa_days_outside] = outside if preview
      info[:visa_missing] = visa.nil? || outside.to_i.positive?
      if outside.to_i.positive?
        gap = visa_history.first_gap(preview)
        info[:visa_start] = gap.begin.iso8601
        info[:visa_end] = gap.end.iso8601
        info[:visa_gap] = [gap.begin, gap.end].uniq.map { |date| I18n.l(date, format: :travel) }.join(' – ')
      end
      info[:visa_status] = if !info[:visa_missing]
                             t('days.tooltip.valid_visa')
                           elsif visa_history.recorded?
                             t('days.tooltip.outside_visa')
                           else
                             t('days.tooltip.no_visa')
                           end
      limit = visa&.entry_limit
      if limit.to_i.positive?
        count = preview ? visa_history.entry_count_for(preview) : visa_history.entry_count_on(date, visa)
        info[:visa_entries_exceeded] = count > limit
        info.delete(:visa_status) if info[:visa_entries_exceeded] && !info[:visa_missing]
        key = info[:visa_entries_exceeded] ? 'days.tooltip.entries_exceeded' : 'days.tooltip.entries'
        info[:visa_entries] = t(key, count: count, total: limit)
      end
      info
    end

    def render_visit_form(title, status: :ok)
      render json: {
        html: render_to_string(partial: 'visits/form', formats: [:html]),
        title: title,
        save_label: t('common.save'),
        errors: @visit.errors
      }, status: status
    end

    # Use callbacks to share common setup or constraints between actions.
    def set_visit
      @visit = current_person.visits.find(params[:id])
    end

    # Never trust parameters from the scary internet, only allow the white list through.
    def visit_params
      permitted = params.require(:visit).permit(:entry_date, :exit_date, :country_id, :country_code)
      if permitted.key?(:country_code)
        country_code = permitted.delete(:country_code)
        # An explicit blank clears the association for validation; omission
        # preserves it for partial updates and legacy country_id submissions.
        permitted[:country_id] = country_code.present? ? Country.find_by(country_code: country_code.to_s.upcase)&.id : nil
      end
      permitted
    end

    def set_country_options
      @country_options = CountryCatalog.country_options.to_json
    end
    
    def set_visits_meta_tags
      # More specific title for visits page
      @meta_title = I18n.t('visits.page_title') + ' | ' + I18n.t('common.schengen_calculator')
      @meta_description = I18n.t('visits.meta_description', default: I18n.t('default_description'))
      @og_type = 'website'
      @og_url = "https://#{request.host_with_port}#{seo_canonical_path}"
      # Use schengen map image for visits page
      image_path = view_context.asset_path('og-card.png')
      @og_image = "https://#{request.host_with_port}#{image_path}"
      @og_site_name = I18n.t('common.schengen_calculator')
      localized_home_url = view_context.seo_url('/', locale: I18n.locale)
      
      # Structured data for visits page
      @json_ld_data = {
        "@context" => "https://schema.org",
        "@type" => "WebPage",
        "name" => @meta_title,
        "description" => @meta_description,
        "url" => @og_url,
        "breadcrumb" => {
          "@type" => "BreadcrumbList",
          "itemListElement" => [
            {
              "@type" => "ListItem",
              "position" => 1,
              "name" => I18n.t('common.home'),
              "item" => localized_home_url
            },
            {
              "@type" => "ListItem",
              "position" => 2,
              "name" => I18n.t('visits.page_title'),
              "item" => @og_url
            }
          ]
        },
        "mainEntity" => {
          "@type" => "SoftwareApplication",
          "name" => I18n.t('common.schengen_calculator'),
          "applicationCategory" => "UtilitiesApplication",
          "description" => I18n.t('planner.trip_prompt')
        }
      }
    end
    
    # Handle visit not found (doesn't exist or doesn't belong to current person)
    def visit_not_found
      respond_to do |format|
        format.html { 
          redirect_to calculator_visits_path(locale: I18n.locale),
                      alert: 'Visit not found or you do not have permission to access it.'
        }
        format.json { render json: { error: 'Visit not found' }, status: :not_found }
      end
    end

    # Validate redirect path to prevent open redirect vulnerabilities
    # Only allows relative paths within the application
    def safe_redirect_path?(path)
      return false if path.blank?
      
      # Reject protocol-relative URLs before parsing (defense-in-depth)
      # While URI.parse would catch these, explicit early rejection is clearer and faster
      return false if path.start_with?('//')
      
      uri = URI.parse(path)
      
      # Reject if it has a scheme (http://, https://, javascript:, etc.)
      return false if uri.scheme.present?
      
      # Reject if it has a host
      return false if uri.host.present?
      
      # Only allow paths starting with /
      return false unless path.start_with?('/')
      
      # Whitelist specific application paths for defense-in-depth
      # Using start_with? intentionally allows sub-paths and query params:
      #   ✓ /days/2024/12
      #   ✓ /en/days?year=2025&month=1&day=15
      #   ✓ /visits/123/edit
      allowed_paths = ['/days', '/visits', '/people', '/visas', '/my/days', '/my/visits', '/my/visas']
      I18n.available_locales.each do |locale|
        allowed_paths += ["/#{locale}/days", "/#{locale}/visits", "/#{locale}/people", "/#{locale}/visas",
                          "/#{locale}/my/days", "/#{locale}/my/visits", "/#{locale}/my/visas"]
      end
      
      return false unless allowed_paths.any? { |allowed| path.start_with?(allowed) }
      
      true
    rescue URI::InvalidURIError
      false
    end
end
