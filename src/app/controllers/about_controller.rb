class AboutController < ApplicationController
  include PublicPage
  helper_method :nationality_visa_requirement_text
  REVIEW_DATES = Hash.new(Date.new(2026, 12, 4)).merge(en: Date.new(2026, 12, 11), tr: Date.new(2026, 12, 5)).freeze

  # GET /
  def home
    @country = nil
    @full_width_layout = true
    set_about_meta_tags(is_home: true)
  end

  # GET /about/
  # GET /about/:nationality
  def about
    set_country_from_params
    return if performed?

    set_about_meta_tags
  end

  # GET /disclaimer/
  def disclaimer
    set_page_meta_tags('Disclaimer')
  end
  
  # GET /privacy/
  def privacy
    set_page_meta_tags('Privacy Policy')
  end

  def datadeletion
    set_page_meta_tags('Data Deletion')
  end
  
  private

  def set_country_from_params
    @country = nil
    return if params[:nationality].blank?

    slug = params[:nationality]
    codes = CountryCatalog.guide_codes(slug)
    codes = [slug.upcase] if PassportCatalog.find_by_code(slug)
    if codes.many? || (codes.one? && CountryCatalog.find_by_code(codes.first) && !PassportCatalog.find_by_code(codes.first))
      # A former territory URL is still reachable, but is never a passport verdict.
      if codes.one?
        path = canonical_nationality_path(CountryCatalog.find_by_code(codes.first))
        return redirect_to(path, status: :moved_permanently) unless request.path == path
      end
      @retired_places = codes.reject { |code| PassportCatalog.find_by_code(code) }
                             .filter_map { |code| CountryCatalog.find_by_code(code)&.name }
      @country_choices = codes.filter_map { |code| PassportCatalog.find_by_code(code) }
      return
    end

    @country = PassportCatalog.find_by_code(codes.first)
    raise ActionController::RoutingError, 'Page Not Found' unless @country

    canonical_path = canonical_nationality_path(@country)
    redirect_to canonical_path, status: :moved_permanently unless request.path == canonical_path
  end

  def canonical_nationality_path(country)
    locale_prefix = route_locale ? "/#{route_locale}" : ''
    "#{locale_prefix}/about/#{ERB::Util.url_encode(country.guide_slug)}"
  end
  
  def set_about_meta_tags(is_home: false)
    @last_reviewed_date = REVIEW_DATES[I18n.locale]

    if @country
      nationality_title = I18n.t('about.nationality.tourist_travel_requirements_title',
                                 nationality_plural: @country.guide_nationality_plural)
      @meta_title = "#{nationality_title} | #{I18n.t('common.schengen_calculator')}"
      @meta_description = "#{nationality_visa_requirement_text(@country)} #{I18n.t('default_description')}".squish.truncate(160)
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
      "citation" => ABOUT_OFFICIAL_SOURCE_URLS,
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
          "@type" => "Country",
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

  def nationality_visa_requirement_text(country)
    key = if country.freedom_of_movement
            :visa_not_required
          elsif country.visa_required?
            :visa_required
          elsif country.biometric_required
            :visa_exempt_biometric
          elsif country.conditional?
            :visa_passport_dependent
          else
            :visa_exempt
          end
    I18n.t("about.nationality.#{key}", country: country.name)
  end

end
