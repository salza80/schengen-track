class AboutController < ApplicationController
  include PublicPage
  GUIDE_MODIFIED = Date.new(2026, 12, 17)
  HOME_REVIEW_DATES = Hash.new(Date.new(2026, 12, 4)).merge(en: Date.new(2026, 12, 11), tr: Date.new(2026, 12, 5)).freeze

  # GET /
  def home
    @country = nil
    @full_width_layout = true
    set_about_meta_tags(is_home: true)
  end

  # GET /about/
  # GET /about/:passport
  def about
    set_country_from_params
    return if performed?

    load_conditions if @country
    set_about_meta_tags
  end

  # Public /about paths discard query strings at the edge. A plain GET form
  # needs a separate redirect route when the picker script is unavailable.
  def lookup
    response.headers['Cache-Control'] = 'no-store'
    passport = PassportCatalog.find_by_code(params[:code]) if params[:code].is_a?(String)
    redirect_to passport ? canonical_passport_path(passport) : about_path(locale: route_locale)
  end

  def answer
    response.headers['X-Robots-Tag'] = 'noindex'
    @country = PassportCatalog.find_by_code(params[:code])
    return head :not_found unless @country && @country.code == params[:code]

    load_conditions
    render partial: 'passport', locals: { passport: @country, conditions: @conditions }
  end

  # GET /disclaimer/
  def disclaimer
    set_page_meta_tags(t('common.disclaimer'))
  end
  
  # GET /privacy/
  def privacy
    set_page_meta_tags(t('about.privacy.privacy_policy_title'))
  end

  def datadeletion
    set_page_meta_tags(t('about.datadeletion.title'))
  end
  
  private

  def load_conditions
    @conditions = @country.active_conditions
    # An edge copy must never outlive a temporary note's review deadline.
    deadline = @conditions.filter_map { |note| note['review_by'] }.min
    if deadline
      ttl = (Date.iso8601(deadline).in_time_zone - Time.current).floor.clamp(0, PublicPage::EDGE_TTL)
      response.headers['Cache-Control'] = "public, max-age=0, s-maxage=#{ttl}, must-revalidate"
    end
  end

  def set_country_from_params
    @country = nil
    # Preserve bookmarked Guide queries. A path slug takes precedence.
    slug = params[:passport].presence || params[:nationality]
    return if slug.blank?
    raise ActionController::RoutingError, 'Page Not Found' unless slug.is_a?(String)

    codes = CountryCatalog.guide_codes(slug)
    codes = [slug.upcase] if PassportCatalog.find_by_code(slug)
    if codes.many? || (codes.one? && CountryCatalog.find_by_code(codes.first) && !PassportCatalog.find_by_code(codes.first))
      # A former territory URL is still reachable, but is never a passport verdict.
      if codes.one?
        path = canonical_passport_path(CountryCatalog.find_by_code(codes.first))
        return redirect_to(path, status: :moved_permanently) unless canonical_passport_request?(path)
      end
      @retired_places = codes.reject { |code| PassportCatalog.find_by_code(code) }
                             .filter_map { |code| CountryCatalog.find_by_code(code)&.name }
      @country_choices = codes.filter_map { |code| PassportCatalog.find_by_code(code) }
      return
    end

    @country = PassportCatalog.find_by_code(codes.first)
    unless @country
      if request.path_parameters[:passport].present?
        return redirect_to about_path(locale: route_locale), status: :moved_permanently, allow_other_host: false
      end

      raise ActionController::RoutingError, 'Page Not Found'
    end

    canonical_path = canonical_passport_path(@country)
    redirect_to canonical_path, status: :moved_permanently unless canonical_passport_request?(canonical_path)
  end

  def canonical_passport_path(country)
    locale_prefix = route_locale ? "/#{route_locale}" : ''
    "#{locale_prefix}/about/#{ERB::Util.url_encode(country.guide_slug)}"
  end

  # API Gateway supplies a decoded UTF-8 path while direct Rack requests keep
  # percent escapes. Compare both in the same decoded, composed form.
  def canonical_passport_request?(canonical_path)
    canonical_path = normalized_utf8_path(canonical_path)
    request_path = normalized_utf8_path(request.path)
    canonical_path && request_path && request_path == canonical_path
  end
  
  def set_about_meta_tags(is_home: false)
    @last_reviewed_date = is_home ? HOME_REVIEW_DATES[I18n.locale] : GUIDE_MODIFIED

    if @country
      passport_title = I18n.t('about.passport.tourist_travel_requirements_title',
                              nationality_plural: @country.guide_nationality_plural)
      @meta_title = "#{passport_title} | #{I18n.t('common.schengen_calculator')}"
      @meta_description = "#{@country.name} — #{@country.guidance_message} #{I18n.t('passports.verify')}".squish.truncate(160)
    elsif @retired_places.present?
      @meta_title = "#{@retired_places.join(', ')} — #{I18n.t('passports.picker')} | #{I18n.t('common.schengen_calculator')}"
      @meta_description = I18n.t('passports.place', place: @retired_places.first).squish.truncate(160)
    elsif is_home
      @meta_title = I18n.t('default_title')
      @meta_description = I18n.t('default_description')
    else
      @meta_title = I18n.t('about.page_title', default: 'About') + ' | ' + I18n.t('common.schengen_calculator')
      @meta_description = I18n.t('about.meta_description', default: I18n.t('default_description'))
    end
    @og_type = 'website'
    @og_url = "https://#{request.host_with_port}#{seo_canonical_path}"
    @og_image = absolute_asset_url('og-card.png')
    @og_site_name = I18n.t('common.schengen_calculator')
    
    @json_ld_data = [
      about_page_schema(is_home: is_home),
      faq_schema(is_home: is_home)
    ]
  end

  def about_page_schema(is_home: false)
    page_url = canonical_url(seo_canonical_path)
    breadcrumb_items = [
      {
        "@type" => "ListItem",
        "position" => 1,
        "name" => I18n.t('common.home'),
        "item" => canonical_url('/')
      }
    ]
    unless is_home
      breadcrumb_items << {
        "@type" => "ListItem",
        "position" => 2,
        "name" => I18n.t('about.link'),
        "item" => page_url
      }
    end

    schema = {
      "@context" => "https://schema.org",
      "@type" => (is_home ? "WebPage" : "AboutPage"),
      "@id" => "#{page_url}#webpage",
      "name" => @meta_title,
      "description" => @meta_description,
      "url" => page_url,
      "inLanguage" => I18n.locale.to_s,
      "dateModified" => @last_reviewed_date.iso8601,
      "lastReviewed" => @last_reviewed_date.iso8601,
      "citation" => ABOUT_OFFICIAL_SOURCE_URLS + [PassportCatalog.official_guidance_url],
      "isPartOf" => {
        "@type" => "WebSite",
        "@id" => "#{CANONICAL_SITE_URL}/#website",
        "name" => I18n.t('common.schengen_calculator'),
        "url" => "#{CANONICAL_SITE_URL}/"
      },
      "publisher" => organization_schema(include_logo: true),
      "breadcrumb" => {
        "@type" => "BreadcrumbList",
        "itemListElement" => breadcrumb_items
      },
      "mainEntity" => {
        "@type" => "WebApplication",
        "@id" => "#{CANONICAL_SITE_URL}/#app",
        "name" => I18n.t('common.schengen_calculator'),
        "url" => "#{CANONICAL_SITE_URL}/",
        "description" => I18n.t('default_description'),
        "applicationCategory" => "UtilityApplication",
        "operatingSystem" => "Any",
        "offers" => {
          "@type" => "Offer",
          "price" => "0",
          "priceCurrency" => "USD"
        }
      }
    }

    if @country
      schema["about"] = [
        {
          "@type" => "Thing",
          "name" => "Schengen Area"
        },
        {
          "@type" => "Thing",
          "name" => @country.name
        }
      ]
    end

    schema
  end

  def faq_schema(is_home: false)
    faq_indices = is_home ? [1, 11, 2, 3, 6, 8] : [1, 11, 2, 3, 12, 13, 4, 5, 6, 7, 8, 9, 10]
    {
      "@context" => "https://schema.org",
      "@type" => "FAQPage",
      "@id" => "#{canonical_url(seo_canonical_path)}#faq",
      "inLanguage" => I18n.locale.to_s,
      "mainEntity" => faq_indices.map do |index|
        {
          "@type" => "Question",
          "name" => I18n.t("about.about.faq.q#{index}.question"),
          "acceptedAnswer" => {
            "@type" => "Answer",
            "text" => I18n.t("about.about.faq.q#{index}.answer")
          }
        }
      end
    }
  end
  
  def set_page_meta_tags(page_name)
    @meta_title = "#{page_name} - #{I18n.t('common.schengen_calculator')}"
    @meta_description = I18n.t('default_description')
    @og_type = 'website'
    @og_url = "https://#{request.host_with_port}#{seo_canonical_path}"
    @og_image = absolute_asset_url('og-card.png')
    @og_site_name = I18n.t('common.schengen_calculator')
  end
end
