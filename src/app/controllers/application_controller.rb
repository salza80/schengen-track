class ApplicationController < ActionController::Base
  include DocumentContentSecurity
  CANONICAL_SITE_URL = 'https://schengen-calculator.com'.freeze
  SEO_LOCALE_PREFIX_PATTERN = %r{\A/(?:#{Regexp.union(I18n.available_locales.map(&:to_s))})(?=/|\z)}.freeze
  SCHENGEN_AREA_SOURCE_URL = 'https://home-affairs.ec.europa.eu/policies/schengen/schengen-area_en'.freeze
  VISA_REQUIREMENTS_SOURCE_URL = 'https://eur-lex.europa.eu/legal-content/EN/TXT/?uri=CELEX:02018R1806-20251230'.freeze
  EU_VISA_POLICY_SOURCE_URL = PassportCatalog::OFFICIAL_GUIDANCE_URL
  ETIAS_FAQ_SOURCE_URL = 'https://travel-europe.europa.eu/en/etias/faq'.freeze
  ETIAS_OVERVIEW_SOURCE_URL = 'https://travel-europe.europa.eu/en/etias/about-etias/what-is-etias'.freeze
  ETIAS_FEE_SOURCE_URL = 'https://travel-europe.europa.eu/en/etias/about-etias/news-corner/ETIAS-will-cost-EUR-20'.freeze
  SHORT_STAY_CALCULATOR_SOURCE_URL = 'https://home-affairs.ec.europa.eu/policies/schengen/schengen-visas/short-stay-calculator_en'.freeze
  AIRPORT_TRANSIT_SOURCE_URL = 'https://home-affairs.ec.europa.eu/policies/schengen/schengen-visas/applying-schengen-visa_en'.freeze
  UK_SCHENGEN_TRAVEL_SOURCE_URL = 'https://www.gov.uk/travel-to-eu-schengen-area'.freeze
  ETIAS_LAUNCH_SOURCE_URL = 'https://publications.europa.eu/resource/cellar/43630bfa-ed7f-11f1-a9c0-01aa75ed71a1.0001.03/DOC_1'.freeze
  EES_FAQ_SOURCE_URL = 'https://travel-europe.europa.eu/en/ees/faq'.freeze
  CYPRUS_SCHENGEN_READINESS_SOURCE_URL = 'https://home-affairs.ec.europa.eu/news/commission-concludes-cyprus-ready-fully-integrate-schengen-area-2026-12-01_en'.freeze
  CYPRUS_SCHENGEN_PARLIAMENT_SOURCE_URL = 'https://research.europarl.europa.eu/EPRS_ATA%282026%29799347'.freeze
  SCHENGEN_COUNCIL_SOURCE_URL = 'https://www.consilium.europa.eu/policies/schengen-area/'.freeze
  CYPRUS_VISA_SOURCE_URL = 'https://www.gov.cy/mfa/en/documents/categories-of-persons-and-countries-whose-nationals-do-not-require-a-visa/'.freeze

  BLOG_OFFICIAL_SOURCE_URLS = [
    SCHENGEN_AREA_SOURCE_URL,
    VISA_REQUIREMENTS_SOURCE_URL,
    SHORT_STAY_CALCULATOR_SOURCE_URL
  ].freeze

  ABOUT_OFFICIAL_SOURCE_URLS = [
    SCHENGEN_AREA_SOURCE_URL,
    VISA_REQUIREMENTS_SOURCE_URL,
    EU_VISA_POLICY_SOURCE_URL,
    ETIAS_FAQ_SOURCE_URL,
    ETIAS_OVERVIEW_SOURCE_URL,
    ETIAS_FEE_SOURCE_URL,
    ETIAS_LAUNCH_SOURCE_URL,
    EES_FAQ_SOURCE_URL,
    AIRPORT_TRANSIT_SOURCE_URL,
    UK_SCHENGEN_TRAVEL_SOURCE_URL
  ].freeze

  around_action :switch_locale
  before_action :restore_guest_calculation, unless: :public_static_page?
  before_action :sync_session_hint_cookie, unless: -> { task_controller? || public_static_page? }
  after_action :set_flash_hint
  # Prevent CSRF attacks by raising an exception.
  # For APIs, you may want to use :null_session instead.
  protect_from_forgery with: :exception
  # skip_before_action :verify_authenticity_token

  helper_method :current_user_or_guest_user, :current_person, :anonymous_calculator?,
                :calculator_passport_selected?, :visa_creation_available?, :visas_tab_available?, :seo_canonical_path,
                :calculator_visits_path, :calculator_days_path, :calculator_visas_path

  def default_url_options
    { locale: I18n.locale }
  end

  private

  def organization_schema(include_logo: false)
    schema = {
      "@type" => "Organization",
      "@id" => "#{CANONICAL_SITE_URL}/#organization",
      "name" => I18n.t('common.schengen_calculator'),
      "url" => "#{CANONICAL_SITE_URL}/"
    }

    schema["logo"] = image_object_schema('med.png') if include_logo

    schema
  end

  def image_object_schema(asset_name)
    {
      "@type" => "ImageObject",
      "url" => canonical_asset_url(asset_name)
    }
  end

  def canonical_url(path = '/')
    normalized_path = path.to_s
    normalized_path = "/#{normalized_path}" unless normalized_path.start_with?('/')
    "#{CANONICAL_SITE_URL}#{normalized_path}"
  end

  def seo_canonical_path(path = request.path, locale: I18n.locale)
    page_path = path.to_s.sub(SEO_LOCALE_PREFIX_PATTERN, '').presence || '/'
    page_path = page_path.sub(%r{\A/my/(visits|days)(?=\.|/|\z)}, '/\1')
    return page_path if locale.to_sym == I18n.default_locale.to_sym

    "/#{locale}#{page_path == '/' ? '' : page_path}"
  end

  def canonical_asset_url(asset_name)
    "#{CANONICAL_SITE_URL}#{view_context.asset_path(asset_name)}"
  end

  def absolute_asset_url(asset_name)
    "https://#{request.host_with_port}#{view_context.asset_path(asset_name)}"
  end

  def switch_locale(&action)
    locale = route_locale || I18n.default_locale
    I18n.with_locale(locale, &action)
  end

  def route_locale
    raw_locale = request.path_parameters[:locale].presence
    I18n.available_locales.find { |locale| locale.to_s == raw_locale.to_s }
  end

  def current_user_or_guest_user
    return @current_user_or_guest_user if defined?(@current_user_or_guest_user)
    return @current_user_or_guest_user = nil if public_static_page?

    @current_user_or_guest_user = current_user || guest_user
  end

  def current_person
    return @current_person if defined?(@current_person)

    user = current_user_or_guest_user
    person = Person.find_by(id: session[:current_person_id], user: user) if user && session[:current_person_id]
    person ||= user.people.find_by(is_primary: true) if user
    person ||= user.people.first if user

    @current_person = person || draft_calculator_person
  end

  def anonymous_calculator?
    current_user_or_guest_user.nil?
  end

  def active_calculator_context?
    current_user_or_guest_user.present? || selected_calculator_passport.present?
  end

  def visa_creation_available?
    (!anonymous_calculator? || calculator_passport_selected?) && current_person.visa_tracking?
  end

  def visas_tab_available?
    # Keep stored visas manageable after a change in the traveler's classification.
    visa_creation_available? || (!anonymous_calculator? && current_person.visas.exists?)
  end

  def calculator_visits_path(options = {})
    return visits_path(options) if public_static_page?

    active_calculator_context? ? private_visits_path(options) : visits_path(options)
  end

  def calculator_days_path(options = {})
    return days_path(options) if public_static_page?

    active_calculator_context? ? private_days_path(options) : days_path(options)
  end

  def calculator_visas_path(options = {})
    private_visas_path(options)
  end

  def calculator_passport_selected?
    selected_calculator_passport.present?
  end
  
  private

  def task_controller?
    controller_name == 'tasks'
  end

  def public_static_page?
    @public_static_page == true
  end

  def restore_guest_calculation
    return if params[:guest_calculation].blank?
    return unless request.get? || request.head?

    response.headers['Referrer-Policy'] = 'no-referrer'
    response.headers['Cache-Control'] = 'private, no-store'
    return head :bad_request unless params[:guest_calculation].is_a?(String)

    redirect_to calculation_link_path(params[:guest_calculation], only_path: true), allow_other_host: false
  end

  def guest_user
    return unless session[:guest_user_id]

    user = User.find_by(id: session[:guest_user_id], guest: true)
    unless user
      session.delete(:guest_user_id)
      session.delete(:current_person_id)
    end
    user
  end

  def draft_calculator_person
    @draft_calculator_person ||= AnonymousCalculator::DraftPerson.new(
      first_name: 'Guest',
      last_name: 'User',
      passport: selected_calculator_passport
    )
  end

  def selected_calculator_passport
    return @selected_calculator_passport if defined?(@selected_calculator_passport)
    return @selected_calculator_passport = nil if public_static_page?

    # Every current write clears the old key. If both exist, the previous
    # release wrote a newer selection during rollback.
    if session.key?(:calculator_nationality_code)
      session[:calculator_passport_code] = session.delete(:calculator_nationality_code)
    end
    @selected_calculator_passport = PassportCatalog.find_by_code(
      session[:calculator_passport_code], locale: route_locale || I18n.default_locale
    )
  end

  # Temporary until #360. A browser tab opened before cutover can still
  # submit the same passport picker under its former form name.
  def normalize_passport_form(fields)
    if request.form_data? && fields.is_a?(ActionController::Parameters) &&
       !fields.key?(:passport_code) && fields.key?(:nationality_code)
      fields[:passport_code] = fields.delete(:nationality_code)
    end
    fields
  end

  def profile_attributes(scope, person)
    fields = normalize_passport_form(params.require(scope))
    attributes = fields.permit(:first_name, :last_name, :passport_code)
    if attributes.key?(:passport_code)
      code = attributes.delete(:passport_code)
      category = PassportCategory.resolve(code)
      raise ActiveRecord::RecordNotFound if code.present? && !category

      attributes[:passport_category] = category
    end
    if fields.key?(:visa_tracking_enabled) && Person.column_names.include?('visa_tracking_enabled')
      passport = attributes.key?(:passport_category) ? PassportCatalog.find_by_code(category&.code) : person&.passport
      return attributes unless passport&.tracking_available?

      choice = fields[:visa_tracking_enabled].to_s
      raise ActionController::BadRequest unless %w[0 1 true false].include?(choice)

      attributes[:visa_tracking_enabled] = ActiveModel::Type::Boolean.new.cast(choice)
    end
    attributes
  end

  # A partial update may omit the picker. An explicit blank must not silently
  # retain an existing selection or re-activate a legacy nationality.
  def clearing_passport?(attributes, person)
    attributes.key?(:passport_category) && attributes[:passport_category].nil? && person&.passport.present?
  end

  def calculator_passport_record
    PassportCategory.resolve(selected_calculator_passport&.code)
  end

  def clear_calculator_passport_session
    session.delete(:calculator_nationality_id)
    session.delete(:calculator_nationality_code)
    session.delete(:calculator_passport_code)
    remove_instance_variable(:@selected_calculator_passport) if defined?(@selected_calculator_passport)
  end

  def require_saved_passport
    return if anonymous_calculator? || current_person.passport

    set_private_calculator_cache
    if request.format.html? && request.get?
      render 'shared/passport_required'
    else
      render json: { error: t('passports.picker'), redirect_to: calculator_visits_path(locale: I18n.locale) },
             status: :unprocessable_entity
    end
  end

  def render_calculator_passport_required(open_trip: false)
    redirect_options = { locale: I18n.locale }
    redirect_options[:open] = 'trip' if open_trip
    redirect_path = visits_path(redirect_options)
    message = t('common.choose_passport')

    respond_to do |format|
      format.html { redirect_to redirect_path, alert: message }
      format.json { render json: { error: message, redirect_to: redirect_path }, status: :unprocessable_entity }
    end
  end

  def require_html_or_json!
    head :not_acceptable unless request.negotiate_mime([Mime[:html], Mime[:json]])
  end

  def establish_guest_session(user, person)
    session[:guest_user_id] = user.id
    session[:current_person_id] = person.id
    clear_calculator_passport_session
    @current_user_or_guest_user = user
    @current_person = person
    sync_session_hint_cookie
  end

  def require_calculator_account!
    redirect_to visits_path(locale: I18n.locale) if anonymous_calculator?
  end

  def require_calculator_record_account!
    raise ActiveRecord::RecordNotFound if anonymous_calculator?
  end

  def set_private_calculator_cache
    response.headers['Cache-Control'] = 'private, no-store'
    response.headers['Vary'] = 'Cookie'
  end

  private

  def sync_session_hint_cookie
    user = current_user_or_guest_user
    if user || selected_calculator_passport
      set_session_hint unless cookies[:has_calculator_session] == '1'
    elsif cookies[:has_calculator_session].present?
      clear_session_hint
    end
  end

  def set_session_hint
    # Public-page JavaScript uses this non-sensitive hint, never as authorization.
    cookies[:has_calculator_session] = { value: '1', path: '/', same_site: :lax,
                                        secure: Rails.env.production? }
  end

  def clear_session_hint
    cookies.delete(:has_calculator_session, path: '/')
  end

  def set_flash_hint
    # Public HTML must neither inspect nor consume session-specific messages.
    return if @public_static_page

    if response.redirect? && (flash[:notice].present? || flash[:alert].present?)
      cookies[:has_flash_message] = { value: '1', path: '/', same_site: :lax,
                                     secure: Rails.env.production? }
    elsif !response.redirect?
      cookies.delete(:has_flash_message, path: '/')
    end
  end
end
