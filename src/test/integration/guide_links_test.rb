require 'test_helper'

class GuideLinksTest < ActionDispatch::IntegrationTest
  test 'the Guide explains the Gibraltar counting exception with an official link in each language' do
    I18n.available_locales.each do |locale|
      get "/#{locale}/about"
      assert_response :success
      notice = I18n.t!('visits.gibraltar_scope', locale: locale)
      assert_select '.guide-limitations-card #gibraltar-90-180', count: 1, text: /#{Regexp.escape(notice)}/ do
        assert_select 'a[href=?][target=_blank]', Country::GIBRALTAR_GUIDANCE_URL,
                      text: I18n.t!('visits.gibraltar_official', locale: locale)
      end
    end
  end

  test 'external Guide links open separately in every language' do
    I18n.available_locales.each do |locale|
      get passport_guide_path(locale: locale, passport: 'Ukrainian')
      assert_response :success
      assert_select 'a[href^="https://"]' do |links|
        links.each do |link|
          next if URI(link['href']).host == request.host

          assert_equal '_blank', link['target'], link['href']
          assert_includes link['rel'].to_s.split, 'noopener', link['href']
        end
      end
    end
  end

  test 'sections use the topic regardless of publisher and only appear with links' do
    { 'NZ' => { general: 1, bilateral: 4 }, 'KR' => { bilateral: 2 },
      'CL' => { bilateral: 2, additional: 1 }, 'CN' => { general: 1, additional: 1 },
      'IN' => { general: 1, additional: 3 }, 'RU' => { additional: 1 },
      'MX' => { bilateral: 1, additional: 1 }, 'GE' => { general: 1 }, 'DE' => {} }.each do |code, counts|
      passport = PassportCatalog.find_by_code(code)
      get passport_guide_path(locale: :en, passport: passport.guide_slug)
      assert_response :success
      assert_select '.passport-verification a[href=?]', PassportCatalog.official_guidance_url
      assert_select '.passport-conditions a', count: passport.active_conditions.size
      assert_equal counts.keys.map(&:to_s), css_select('[data-guidance-category]').map { |node| node['data-guidance-category'] }
      counts.each do |category, count|
        assert_select "[data-guidance-category=#{category}] li a[target=_blank]", count: count
      end
      passport.guidance.each do |category, links|
        links.each do |link|
          assert_select "[data-guidance-category=#{category}] [data-guidance-group=#{link.fetch('group')}] a[href=?]",
                        link.fetch('url'), text: /#{Regexp.escape(link.fetch('publisher'))}/
        end
      end
      assert_select '.passport-result-card #additional', count: 1
      assert_select '[data-guidance-category=bilateral] #additional + p', count: counts.key?(:bilateral) ? 1 : 0
    end
  end

  test 'Pakistan separates the EU application checklist from its own advice for Switzerland' do
    passport = PassportCatalog.find_by_code('PK')
    get passport_guide_path(locale: :en, passport: passport.guide_slug)
    assert_response :success
    assert_select '[data-guidance-category=general] [data-guidance-group=eu_guidance] a', text: /applications in Pakistan/
    assert_select '[data-guidance-category=additional] [data-guidance-group=passport_authority] a[href^="https://mofa.gov.pk/"]',
                  text: /Switzerland.*Ministry of Foreign Affairs of Pakistan/
    assert_select '[data-guidance-category=general] [data-guidance-group=passport_authority]', count: 0
  end

  test 'China links to the EU delegation and New Zealand separates SafeTravel from destination waivers' do
    get '/en/about/Chinese'
    assert_select '[data-guidance-category=general] [data-guidance-group=eu_guidance] a[href^="https://www.eeas.europa.eu/delegations/china/"]'
    assert_select '[data-guidance-category] a', text: /Germany/, count: 0

    passport = PassportCatalog.find_by_code('NZ')
    get passport_guide_path(locale: :en, passport: passport.guide_slug)
    assert_select '[data-guidance-category=general] a', text: /SafeTravel/
    assert_select '[data-guidance-category=bilateral] a', text: /Germany.*German Federal Foreign Office/
    assert_equal %w[AT CH DE DK], passport.guidance.fetch('bilateral').pluck('destination_country_code').sort
  end
end
