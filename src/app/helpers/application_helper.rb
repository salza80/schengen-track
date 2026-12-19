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
    guide_locale = request.path_parameters[:locale]
    CountryCatalog.passport_help_places.map do |place, names|
      guide_url = passport_guide_path(locale: guide_locale, passport: place.guide_slug)
      {
        code: place.country_code,
        name: place.name,
        names: names,
        url: (guide_url unless current_page?(guide_url))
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

  LOCALE_NAMES = {
    ar: 'العربية',
    de: 'Deutsch',
    en: 'English',
    es: 'Español',
    fr: 'Français',
    hi: 'हिन्दी',
    'pt-BR': 'Português',
    ru: 'Русский',
    tr: 'Türkçe',
    uk: 'Українська',
    'zh-CN': '中文'
  }.freeze

  def language_selector
    items = locale_navigation_items

    # Return both dropdown (for users) and hidden links (for SEO)
    dropdown = content_tag(:select, class: 'language-select form-control form-control-sm', 'aria-label': 'Select language') do
      items.map do |item|
        content_tag(:option, item[:display], value: item[:url], selected: item[:current])
      end.join.html_safe
    end

    # Hidden links for search engine crawlers (visually hidden without overflowing RTL layouts)
    seo_links = content_tag(:div, class: 'language-links-seo visually-hidden') do
      items.reject { |item| item[:current] }.map do |item|
        link_to(item[:name], item[:url], hreflang: item[:locale].to_s, lang: item[:locale].to_s)
      end.join(' | ').html_safe
    end

    dropdown + seo_links
  end

  def header_language_selector
    items = locale_navigation_items
    current = items.find { |item| item[:current] } || items.first

    content_tag(:li, class: 'nav-item dropdown header-language-item') do
      toggle = content_tag(
        :button,
        type: 'button',
        class: 'nav-link dropdown-toggle header-language-toggle',
        data: { bs_toggle: 'dropdown' },
        aria: { expanded: 'false', label: 'Select language' }
      ) do
        content_tag(:i, '', class: 'fa fa-globe me-1', 'aria-hidden': 'true') +
          content_tag(:span, current[:code])
      end

      menu = content_tag(:ul, class: 'dropdown-menu dropdown-menu-end header-language-menu') do
        items.map do |item|
          link_classes = item[:current] ? 'dropdown-item active' : 'dropdown-item'
          attrs = { class: link_classes, lang: item[:locale].to_s, dir: 'auto' }
          attrs['aria-current'] = 'true' if item[:current]
          content_tag(:li, link_to(item[:display], item[:url], attrs))
        end.join.html_safe
      end

      toggle + menu
    end
  end

  def locale_navigation_items
    locales = Rails.application.config.i18n.available_locales.sort_by { |locale| locale.to_s.downcase }
    current_locale = I18n.locale.to_sym
    calendar_parameters = if controller_name == 'days' && action_name == 'index'
                            params.permit(:year, :month, :day).to_h.symbolize_keys
                          else
                            {}
                          end

    locales.map do |locale|
      code = locale.to_s.upcase
      name = LOCALE_NAMES[locale.to_sym] || code
      url = if controller_name == 'blogs'
              seo_canonical_path(locale: locale)
            else
              url_for(calendar_parameters.merge(locale: locale))
            end

      {
        locale: locale,
        code: code,
        name: name,
        display: "#{code} - #{name}",
        url: url,
        current: locale == current_locale
      }
    end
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
