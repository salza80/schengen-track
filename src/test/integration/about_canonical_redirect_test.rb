require 'test_helper'

class AboutCanonicalRedirectTest < ActionDispatch::IntegrationTest
  test 'legacy Guide queries redirect without overriding a passport path' do
    get '/en/about', params: { nationality: 'American' }
    assert_redirected_to '/en/about/American'
    get '/en/about/Ukrainian', params: { nationality: 'American' }
    assert_response :success
    assert_select '#user_passport_code option[value="UA"][selected]'
  end

  test 'the Guide lists only exempt countries in the active language' do
    I18n.available_locales.each do |locale|
      get "/#{locale}/about"
      assert_response :success
      names = PassportCatalog.all(locale: locale).select { |entry| entry.requirement == 'visa_free' }.map(&:name)
      assert_select '.visa-exempt-countries', text: names.join(I18n.t('about.about.country_separator', locale: locale))
    end
  end

  test 'shared legacy passport links offer choices instead of guessing' do
    { 'Virgin_Islander' => %w[VG VI], 'Dominican' => %w[DM DO], 'Samoan' => %w[AS WS],
      'Congolese' => %w[CD CG], 'Guinean' => %w[GN GW], 'Sudanese' => %w[SD SS] }.each do |slug, codes|
      get "/en/about/#{slug}"
      assert_response :success
      assert_select '.passport-result-card', count: 0
      codes.each do |code|
        unless PassportCatalog.find_by_code(code)
          assert_select '.guide-hero-lead', text: /#{Regexp.escape(CountryCatalog.find_by_code(code).name)}/
          next
        end

        assert_select ".guide-hero-actions a[href='/en/about/#{code}']", text: CountryCatalog.find_by_code(code).name
      end
    end
  end

  test 'distinct codes select distinct countries and visa answers' do
    %w[VI VG AS JE].each do |code|
      get "/en/about/#{code}"
      assert_response :success
      assert_select '.passport-result-card', count: 0
      assert_select '#user_passport_code option[selected]', count: 0
      assert_select "#user_passport_code option[value='#{code}']", count: 0
    end
    %w[DM DO WS].each do |code|
      get "/en/about/#{code}"
      assert_response :success
      country = CountryCatalog.find_by_code(code)
      assert_select '#user_passport_code option[selected]', count: 1
      assert_select "#user_passport_code option[value='#{code}'][selected]", text: country.name
      assert_select 'h1', text: /#{Regexp.escape(country.name)}/
      expected = { 'DM' => /generally not required/, 'WS' => /generally not required/ }
      assert_select '.guide-hero-lead', text: expected.fetch(code, /generally required/)
    end
  end

  test 'accented legacy names have a stable encoded canonical URL' do
    get '/en/about/CW'
    assert_redirected_to '/en/about/Cura%C3%A7aoan'
    follow_redirect!
    assert_response :success
  end

  test 'accented canonical Guide URLs return success when directly requested or decoded by the edge' do
    slugs = CountryCatalog.all(locale: :en).map(&:guide_slug).reject(&:ascii_only?)
    assert_equal %w[Barthélemois Curaçaoan Monégasque São_Tomean Åland_Islander].sort, slugs.sort
    prefixes = [''] + I18n.available_locales.map { |locale| "/#{locale}" }

    slugs.each do |slug|
      encoded_slug = ERB::Util.url_encode(slug)
      prefixes.each do |prefix|
        encoded_path = "#{prefix}/about/#{encoded_slug}"
        canonical_path = prefix == '/en' ? encoded_path.delete_prefix('/en') : encoded_path
        canonical_url = "https://www.example.com#{canonical_path}"

        get encoded_path
        assert_response :success, encoded_path
        assert_select 'link[rel="canonical"][href=?]', canonical_url

        get encoded_path, env: { 'PATH_INFO' => "#{prefix}/about/#{slug}" }
        assert_response :success, "edge-decoded #{encoded_path}"
        assert_select 'link[rel="canonical"][href=?]', canonical_url
      end
    end
  end

  test 'accented Guide pages keep localized territory prompts and passport guidance when decoded by the edge' do
    { 'BL' => false, 'CW' => false, 'ST' => true }.each do |code, passport_page|
      I18n.available_locales.each do |locale|
        country = CountryCatalog.find_by_code(code, locale: locale)
        prefix = locale == :en ? '' : "/#{locale}"
        encoded_path = "#{prefix}/about/#{ERB::Util.url_encode(country.guide_slug)}"

        get encoded_path, env: { 'PATH_INFO' => "#{prefix}/about/#{country.guide_slug}" }

        assert_response :success, "#{locale} #{code}"
        if passport_page
          assert_select ".passport-result-card[data-passport=#{code}][data-locale='#{locale}']"
        else
          assert_select 'h1', text: I18n.t('passports.picker', locale: locale)
          assert_select '.guide-hero-lead', text: /#{Regexp.escape(country.name)}/
          assert_select '.passport-result-card', count: 0
        end
      end
    end
  end

  test 'accented aliases redirect once to the encoded localized canonical Guide' do
    aliases = [
      %w[barthélemois BL Barthélemois],
      %w[BL BL Barthélemois],
      %w[curaçaoans CW Curaçaoan],
      %w[CW CW Curaçaoan],
      %w[são_tomean ST São_Tomean],
      %w[ST ST São_Tomean]
    ]
    aliases.each do |slug, code, canonical_slug|
      ['', '/zh-CN'].each do |prefix|
        get "#{prefix}/about/#{ERB::Util.url_encode(slug)}"
        canonical_path = "#{prefix}/about/#{ERB::Util.url_encode(canonical_slug)}"

        assert_response :moved_permanently
        assert_redirected_to canonical_path
        get canonical_path, env: { 'PATH_INFO' => "#{prefix}/about/#{canonical_slug}" }
        assert_response :success, "#{code} #{prefix}"
      end
    end

    get '/zh-CN/about', params: { nationality: 'São_Tomean' }
    assert_response :moved_permanently
    assert_redirected_to '/zh-CN/about/S%C3%A3o_Tomean'
  end

  test 'decomposed accented Guide aliases resolve to the composed canonical URL' do
    slug = CountryCatalog.find_by_code('BL').guide_slug.unicode_normalize(:nfd)
    encoded_path = "/about/#{ERB::Util.url_encode(slug)}"
    [{}, { 'PATH_INFO' => "/about/#{slug}" }].each do |env|
      get encoded_path, env: env
      assert_response :success
      assert_select 'link[rel="canonical"][href="https://www.example.com/about/Barth%C3%A9lemois"]'
    end
  end

  test 'unmatched passport paths redirect directly to the main Guide in the same locale' do
    %w[Bermudan Gibralterian Alandic Arubian Curacao Unknown%20Place %C3%89tranger ZZ].each do |slug|
      ['', '/en', '/de'].each do |prefix|
        get "#{prefix}/about/#{slug}"

        assert_response :moved_permanently
        assert_redirected_to "#{prefix}/about"
        follow_redirect!
        assert_response :success
        assert_select '.passport-result-card', count: 0
      end
    end
  end

  test 'unmatched legacy queries and answer codes do not use the Guide fallback' do
    assert_raises(ActionController::RoutingError) { get '/en/about', params: { nationality: 'Unknown_Place' } }
    assert_raises(ActionController::RoutingError) { get '/en/about', params: { passport: 'Unknown_Place' } }
    get '/en/about/answers/ZZ'
    assert_response :not_found
  end

  test 'code redirects preserve established URLs and qualify biometric exemptions' do
    get '/en/about/UA'
    assert_redirected_to '/en/about/Ukrainian'
    follow_redirect!
    assert_select '.guide-hero-lead, .passport-result-card p:first-of-type', text: /Conditions apply/, count: 2
    assert_select 'meta[name="description"][content*="Conditions apply"]'
    assert_select '.passport-conditions li', text: /biometric/, count: 1
    assert_select 'a[href*=border-crossing_en]', text: 'European Commission', minimum: 1
  end

  test 'citizenship selector has a stable visible label and no selection on the generic page' do
    get '/en/about'

    assert_response :success
    assert_select 'label[for="user_passport_code"]', text: 'Passport you’ll travel with'
    assert_select '#user_passport_code', count: 1
    assert_select '#user_passport_code option[selected]:not([value=""])', count: 0
  end

  test 'about page has a matching canonical and one alternate per locale' do
    get '/en/about'

    assert_response :success
    assert_select 'link[rel="canonical"]', count: 1 do |links|
      assert_equal 'https://www.example.com/about', links.first['href']
      assert_nil links.first['hreflang']
    end
    assert_select 'link[rel="alternate"][hreflang="en"][href="https://www.example.com/about"]', count: 1
    assert_select 'link[rel="alternate"][hreflang="de"][href="https://www.example.com/de/about"]', count: 1
    assert_select 'link[rel="alternate"][hreflang="x-default"][href="https://www.example.com/about"]', count: 1
    assert_select 'link[rel="alternate"]', count: I18n.available_locales.size + 1
    assert_select 'meta[property="og:url"][content="https://www.example.com/about"]', count: 1

    about_page_schema = json_ld_objects.find { |item| item['@type'] == 'AboutPage' }
    faq_schema = json_ld_objects.find { |item| item['@type'] == 'FAQPage' }
    assert_equal 'https://schengen-calculator.com/about', about_page_schema['url']
    assert_equal 'https://schengen-calculator.com/about#webpage', about_page_schema['@id']
    assert_equal 'https://schengen-calculator.com/about#faq', faq_schema['@id']
  end

  test 'localized about page is self-canonical' do
    get '/de/about'

    assert_response :success
    assert_select 'link[rel="canonical"][href="https://www.example.com/de/about"]', count: 1
    assert_select 'link[rel="alternate"][hreflang="en"][href="https://www.example.com/about"]', count: 1
    assert_select 'meta[property="og:url"][content="https://www.example.com/de/about"]', count: 1
  end

  test 'the About page cites the ETIAS launch source linked in the guide' do
    get '/en/about'
    assert_response :success

    source = ApplicationController::ETIAS_LAUNCH_SOURCE_URL
    assert_select 'a[href=?]', source, text: I18n.t('about.about.etias_commission_link', locale: :en)
    about_page = json_ld_objects.find { |item| item['@type'] == 'AboutPage' }
    assert_includes about_page.fetch('citation'), source
    assert_includes about_page.fetch('citation'), PassportCatalog.official_guidance_url
  end

  test 'English return-date FAQ gives a worked itinerary and links to the calculator and official guide' do
    get '/en/about'
    assert_response :success

    question = 'When can I return to Schengen after leaving?'
    answer = I18n.t('about.about.faq.q3.answer', locale: :en)
    assert_select '#faq-q3 h3', text: question
    assert_select '#faq-q3 .faq-answer p', text: answer
    assert_includes answer, '1 to 30 April uses the remaining 30 days'
    assert_includes answer, 'Staying through 1 May would bring the total to 91'
    assert_select '#faq-q3 a[href=?]', visits_path(locale: :en), text: 'Check your dates with the Schengen Calculator'
    assert_select '#faq-q3 a[href=?]', ApplicationController::SHORT_STAY_CALCULATOR_SOURCE_URL

    faq = json_ld_objects.find { |item| item['@type'] == 'FAQPage' }
    entry = faq.fetch('mainEntity').find { |item| item['name'] == question }
    assert_equal answer, entry.dig('acceptedAnswer', 'text')
  end

  test 'other locales keep their existing return-date FAQ' do
    get '/de/about'
    assert_response :success
    assert_select '#faq-q3 h3', text: I18n.t('about.about.faq.q3.question', locale: :de)
    assert_select '#faq-q3 a', count: 0
  end

  test 'registration instructions distinguish new registration from existing account login' do
    get '/en/about'

    assert_response :success
    assert_select '.step-summary', text: 'Save your trips'
    assert_select '.step-description', text: I18n.t('common.keep_plans_description')
  end

  test 'citizenship selector precedes the country information and selects the page country in every locale' do
    I18n.available_locales.each do |locale|
      assert_no_difference(['User.count', 'Person.count']) { get "/#{locale}/about/American" }
      assert_response :success
      assert_select 'label[for="user_passport_code"]', text: I18n.t('passports.picker', locale: locale)
      assert_select '#user_passport_code', count: 1
      assert_select '#user_passport_code option[selected]', count: 1
      assert_select '#user_passport_code option[value="US"][selected]'
      document = Nokogiri::HTML(response.body)
      selector = document.at_css('#user_passport_code')
      heading = I18n.with_locale(locale) do
        I18n.t('about.passport.short_stay_heading',
               country: CountryCatalog.find_by_code('US', locale: locale).name)
      end
      # The first following heading belongs to the passport information.
      following_heading = selector.xpath('following::h3').first
      assert following_heading
      assert_equal heading, following_heading.text.strip
      assert_includes response.headers['Cache-Control'], 'public'
      assert_nil response.headers['Set-Cookie']
    end
  end

  test 'redirects lowercase passport to canonical stored slug' do
    get '/about/american'

    assert_response :moved_permanently
    assert_redirected_to '/about/American'
  end

  test 'redirects plural passport to its singular canonical slug' do
    get '/about/Americans'

    assert_response :moved_permanently
    assert_redirected_to '/about/American'
  end

  test 'former and current country names redirect to the same passport guide' do
    { 'Macedonia' => 'Macedonian', 'North_Macedonia' => 'Macedonian',
      'Swaziland' => 'Swazi', 'Eswatini' => 'Swazi' }.each do |name, passport|
      ['', '/de'].each do |prefix|
        get "#{prefix}/about/#{name}"
        assert_response :moved_permanently
        assert_redirected_to "#{prefix}/about/#{passport}"
      end
    end
  end

  test 'ignores query locale when redirecting to canonical passport slug' do
    get '/about/american', params: { locale: 'bad-locale' }

    assert_response :moved_permanently
    assert_redirected_to '/about/American'
  end

  test 'uses route locale instead of query locale for canonical passport slug' do
    get '/fr/about/american', params: { locale: 'bad-locale' }

    assert_response :moved_permanently
    assert_redirected_to '/fr/about/American'
  end

  test 'ignores invalid query locale when switching locale' do
    get '/about', params: { locale: 'bad-locale' }

    assert_response :success
    assert_includes response.body, I18n.t('about.about.title', locale: :en)
  end

  test 'about structured data breadcrumbs use route locale labels' do
    get '/fr/about'

    assert_response :success

    about_page_schema = json_ld_objects.find { |item| item['@type'] == 'AboutPage' }
    breadcrumb_items = about_page_schema.dig('breadcrumb', 'itemListElement')

    assert_equal 'Accueil', breadcrumb_items.first['name']
    assert_equal 'À propos', breadcrumb_items.second['name']
  end

  test 'redirects space separated passport to canonical underscore slug' do
    get '/ar/about/Saudi%20Arabian'

    assert_response :moved_permanently
    assert_redirected_to '/ar/about/Saudi_Arabian'
  end

  test 'general and passport guides share the same reading and navigation order' do
    %w[/en/about /en/about/Ukrainian].each do |path|
      get path
      assert_response :success
      sections = %w[length nationality how what visa faq limitations definitions]
      links = sections.map { |id| "##{id}" }
      assert_equal sections, css_select(links.join(', ')).map { |node| node['id'] }
      %w[.page-sidenav .guide-mobile-toc-list].each do |menu|
        assert_equal links, css_select("#{menu} a").map { |node| node['href'] }
      end
      assert_select '.faq-section ~ p a[href*="extended-schengen-stay"]', count: 1
      assert_select '#definitions ~ footer #disclaimer', count: 1
    end
  end

  test 'guide links to optional visa tracking and traveler actions in each locale' do
    I18n.available_locales.each do |locale|
      get "/#{locale}/about"
      assert_response :success
      assert_select '#faq-q9 a[href="#visa-tracking"]', text: I18n.t('about.about.how_to_use.step_2.summary', locale: locale)
      assert_select '#visa-tracking .step-optional', text: I18n.t('about.about.how_to_use.step_5.optional', locale: locale)
      instructions = css_select('#visa-tracking .step-description p').text
      %w[common.visas common.manage_people common.edit passports.enable_tracking common.save].each do |key|
        assert_includes instructions, I18n.t(key, locale: locale)
      end
      %w[visa-tracking travelers].each do |section|
        assert_select "##{section} a[href=?]", people_path(locale: locale), text: I18n.t('common.manage_people', locale: locale)
      end
      assert_select '#travelers a[href=?]', new_person_path(locale: locale), text: I18n.t('common.add_person', locale: locale)
    end
  end

  test 'transit FAQ and official travel links are present in every locale' do
    I18n.available_locales.each do |locale|
      get "/#{locale}/about"
      assert_response :success

      answer = I18n.t('about.about.faq.q7.answer', locale: locale)
      assert_select '#faq-q7 .faq-answer p', text: answer
      assert_select '#faq-q7 a[href=?]', ApplicationController::AIRPORT_TRANSIT_SOURCE_URL
      assert_select 'a[href=?]', ApplicationController::SCHENGEN_AREA_SOURCE_URL
      assert_select '#faq-q4 #brexit', count: 1
      assert_select '#faq-q4 a[href=?]', ApplicationController::UK_SCHENGEN_TRAVEL_SOURCE_URL
      page = json_ld_objects.find { |item| item['@type'] == 'AboutPage' }
      assert_equal AboutController::GUIDE_MODIFIED.iso8601, page.fetch('lastReviewed')
      assert_equal page.fetch('lastReviewed'), page.fetch('dateModified')
      schema = json_ld_objects.find { |item| item['@type'] == 'FAQPage' }
      transit_entry = schema.fetch('mainEntity').find { |entry| entry['name'] == I18n.t('about.about.faq.q7.question', locale: locale) }
      assert_equal answer, transit_entry&.dig('acceptedAnswer', 'text')
    end
  end

  test 'Hindi review date uses the Hindi date format without foreign separators' do
    get '/hi/about'
    assert_response :success

    assert_select '#updated + p', text: /17 दिसंबर 2026/
    assert_select '#updated + p', text: /\bde\b/, count: 0
  end

  test 'the Turkish guide uses the current country name in the list and the selector' do
    get '/tr/about'
    assert_response :success
    assert_select '#visa ~ p', text: /\bKuzey Makedonya\b/
    assert_select '#user_passport_code option[value="MK"]', text: 'Kuzey Makedonya'
  end

  test 'the privacy policy links to support and Google disclosures in every locale' do
    I18n.available_locales.each do |locale|
      get "/#{locale}/privacy"
      assert_response :success
      assert_select 'a[href="mailto:support@schengen-calculator.com"]',
                    text: 'support@schengen-calculator.com', count: 1
      refute_match(/support@company/i, response.body)
      assert_select 'main h1', text: I18n.t('about.privacy.privacy_policy_title', locale: locale)
      assert_select 'main a[href="https://myadcenter.google.com/"][target="_blank"]', count: 1
      assert_select 'main a[href$="#privacy-settings"]', count: 0
      assert_select 'main a[href="https://policies.google.com/technologies/partner-sites"][target="_blank"]', count: 1
      assert_select 'main a[href="https://support.google.com/adsense/answer/9012903"][target="_blank"]', count: 1
    end
  end

  test 'the Guide describes BOTC as a passport category rather than a country' do
    get '/en/about/GB-BOTC'
    assert_response :success
    subjects = json_ld_objects.flat_map { |object| Array(object['about']) }
    assert_includes subjects, { '@type' => 'Thing', 'name' => PassportCatalog.find_by_code('GB-BOTC').name }
  end

  private

  def json_ld_objects
    Nokogiri::HTML(response.body).css('script[type="application/ld+json"]').flat_map do |script|
      document = JSON.parse(script.text)
      document.is_a?(Array) ? document : [document]
    end
  end
end
