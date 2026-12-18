module ApplicationHelper
  # List of RTL (Right-to-Left) locales
  RTL_LOCALES = [:ar].freeze

  def passport_options(selected, mode:)
    choices = PassportCatalog.all.map do |entry|
      data = {}
      if mode == :settings
        data = { classification: entry.classification, tracking: entry.tracking_available?, default: entry.visa_required? }
      end
      if mode == :settings && !entry.conditional?
        data[:reference_guide] = passport_guide_path(locale: I18n.locale, passport: entry.guide_slug)
      end
      if mode == :lookup || (mode == :settings && entry.conditional?)
        locale = mode == :lookup ? request.path_parameters[:locale] : I18n.locale
        data[:guide] = passport_guide_path(locale: locale, passport: entry.guide_slug)
      end
      [entry.name, entry.code, { data: data }]
    end
    options_for_select(choices, selected)
  end

  def passport_help_places
    CountryCatalog.passport_help_places.map do |place, names|
      own_guide = passport_guide_path(locale: request.path_parameters[:locale], passport: place.guide_slug)
      {
        code: place.country_code,
        name: place.name,
        names: names,
        message: t('passports.place', place: place.name),
        url: (passport_guide_path(locale: I18n.locale, passport: place.guide_slug) unless current_page?(own_guide))
      }
    end
  end

  def title(page_title)
    content_for(:title) { page_title.titleize }
  end

  def active_if(options)
    current = params.merge(controller: params[:controller].to_s.delete_prefix('public/'))
    'active' if current.merge(options) == current
  end

  # Check if the current locale uses RTL layout
  def rtl_locale?
    RTL_LOCALES.include?(I18n.locale)
  end

  def default_social_image_url
    "https://#{request.host_with_port}#{asset_path('og-card.png')}"
  end

  def canonical_social_image_url
    "#{ApplicationController::CANONICAL_SITE_URL}#{asset_path('med.png')}"
  end

  def blog_locale(locale = I18n.locale)
    locale unless locale.to_sym == I18n.default_locale
  end

  def seo_canonical_url
    seo_url(locale: I18n.locale)
  end

  def seo_url(path = request.path, locale: I18n.locale)
    "https://#{request.host_with_port}#{seo_canonical_path(path, locale: locale)}"
  end

  def seo_localized_urls
    I18n.available_locales.index_with do |locale|
      seo_url(locale: locale)
    end
  end

  def organization_schema_json_ld
    {
      "@context" => "https://schema.org",
      "@type" => "Organization",
      "@id" => "https://schengen-calculator.com/#organization",
      "name" => I18n.t('common.schengen_calculator'),
      "description" => I18n.t('default_description'),
      "url" => "https://schengen-calculator.com/",
      "logo" => {
        "@type" => "ImageObject",
        "url" => canonical_social_image_url
      },
      "sameAs" => ["https://www.facebook.com/schengencalculator"]
    }.to_json.html_safe
  end

  def language_selector
    locales = Rails.application.config.i18n.available_locales
    current_locale = I18n.locale.to_sym
    
    locale_names = {
      en: 'English',
      de: 'Deutsch',
      es: 'Español',
      hi: 'हिन्दी',
      tr: 'Türkçe',
      'zh-CN': '中文',
      'pt-BR': 'Português',
      ar: 'العربية',
      fr: 'Français'
    }
    calendar_parameters = if controller_name == 'days' && action_name == 'index'
                            params.permit(:year, :month, :day).to_h.symbolize_keys
                          else
                            {}
                          end
    locale_paths = locales.index_with do |locale|
      if controller_name == 'blogs'
        seo_canonical_path(locale: locale)
      else
        url_for(calendar_parameters.merge(locale: locale))
      end
    end
  
    # Return both dropdown (for users) and hidden links (for SEO)
    dropdown = content_tag(:select, class: 'language-select form-control form-control-sm', 'aria-label': 'Select language') do
      locales.map do |locale|
        option_url = locale_paths.fetch(locale)
        locale_display = "#{locale.to_s.upcase} - #{locale_names[locale.to_sym]}"
        content_tag(:option, locale_display, value: option_url, selected: locale == current_locale)
      end.join.html_safe
    end
    
    # Hidden links for search engine crawlers (visually hidden without overflowing RTL layouts)
    seo_links = content_tag(:div, class: 'language-links-seo visually-hidden') do
      locales.map do |locale|
        next if locale == current_locale
        link_url = locale_paths.fetch(locale)
        link_to(locale_names[locale.to_sym] || locale.to_s.upcase, link_url, hreflang: locale.to_s, lang: locale.to_s)
      end.compact.join(' | ').html_safe
    end
    
    dropdown + seo_links
  end

  # Generate breadcrumb JSON-LD structured data
  def breadcrumb_schema(breadcrumbs)
    items = breadcrumbs.each_with_index.map do |crumb, index|
      {
        '@type': 'ListItem',
        position: index + 1,
        name: crumb[:name],
        item: crumb[:url]
      }
    end

    schema = {
      '@context': 'https://schema.org',
      '@type': 'BreadcrumbList',
      itemListElement: items
    }

    content_tag(:script, type: 'application/ld+json') do
      schema.to_json.html_safe
    end
  end

  # Helper to render breadcrumb navigation with schema
  def render_breadcrumbs(breadcrumbs)
    content = content_tag(:nav, class: 'breadcrumbs', 'aria-label': 'Breadcrumb') do
      content_tag(:ol) do
        breadcrumbs.each_with_index.map do |crumb, index|
          content_tag(:li, class: (index == breadcrumbs.length - 1 ? 'active' : '')) do
            if index == breadcrumbs.length - 1
              crumb[:name]
            else
              link_to(crumb[:name], crumb[:url])
            end
          end
        end.join.html_safe
      end
    end

    # Return both navigation and schema
    content + breadcrumb_schema(breadcrumbs)
  end

  # Inline critical CSS for above-the-fold rendering
  # Minified in all environments to catch issues early
  # See app/assets/stylesheets/critical.css for readable source with comments
  def critical_css
    # Cache at class level to persist across requests in same Lambda container
    # Lambda containers handle many requests, so this avoids re-reading/minifying each time
    @@critical_css ||= minify_critical_css
  end

  private

  def minify_critical_css
    css_content = File.read(Rails.root.join('app/assets/stylesheets/critical.css'))
    
    # Use CSSO (CSS Optimizer) for proper minification
    # This handles edge cases like strings with special chars, preserves valid CSS
    Csso.optimize(css_content)
  rescue => e
    # Fallback to unminified if CSSO fails
    Rails.logger.warn("Failed to minify critical CSS: #{e.message}")
    css_content
  end
end
