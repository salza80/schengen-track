require 'test_helper'

class GuideLinksTest < ActionDispatch::IntegrationTest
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

  test 'EU publications are separate from passport authority advice, destination links and condition citations' do
    %w[CN CO DM HN LC RU SC SM UA].each do |code|
      passport = PassportCatalog.find_by_code(code)
      get passport_guide_path(locale: :en, passport: passport.guide_slug)
      assert_response :success
      assert_select '[data-guidance-group=passport_authority]', count: 0
      assert_select '[data-guidance-group=eu_guidance] strong', text: 'European Union guidance'
      assert_select '[data-guidance-group=eu_guidance] a[href=?]', passport.guidance.fetch('eu_guidance').sole.fetch('url')
      assert_select '.passport-conditions a', count: passport.active_conditions.size
      assert_select '[data-guidance-group=destination_guidance] a', count: code == 'HN' ? 1 : 0
    end
  end

  test 'official links render in the Guide HTML, separately from notes and generic guidance' do
    { 'NZ' => [1, 2], 'CL' => [1, 2], 'IN' => [1, 1], 'HK' => [1, 1],
      'GE' => [1, 0], 'PE' => [2, 0], 'BA' => [1, 0],
      'DK-FO' => [1, 0], 'MK' => [1, 0], 'AL' => [1, 0],
      'AD' => [1, 0], 'TL' => [1, 0], 'GB-BOTC' => [0, 1], 'DE' => [0, 0] }.each do |code, (authority, destinations)|
      passport = PassportCatalog.find_by_code(code)
      get passport_guide_path(locale: :en, passport: passport.guide_slug)
      assert_response :success
      assert_select '.passport-verification a[href=?]', PassportCatalog.official_guidance_url
      assert_select '[data-guidance-group]', count: [authority, destinations].count(&:positive?)
      assert_select '[data-guidance-group=passport_authority] a', count: authority
      assert_select '[data-guidance-group=destination_guidance] a', count: destinations
      passport.guidance.fetch('passport_authority', []).each do |link|
        assert_select '[data-guidance-group=passport_authority] a[href=?]', link.fetch('url'), text: /#{Regexp.escape(link.fetch('publisher'))}/
      end
      assert_select '.passport-conditions a', count: passport.active_conditions.size
      assert_select '[data-guidance-group] a', text: /Denmark.*Danish Immigration Service/ if %w[CL NZ].include?(code)
    end
  end
end
