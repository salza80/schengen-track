require 'test_helper'

class AboutWaiverTest < ActionDispatch::IntegrationTest
  test 'the Guide and country results show one neutral bilateral waiver notice in every locale' do
    I18n.available_locales.each do |locale|
      heading = I18n.t!('about.about.additional_requirements.heading', locale: locale)
      notice = I18n.t!('about.about.additional_requirements.description', locale: locale)

      # Malaysia and Australia previously received opposite answers from the country flag.
      ['', '/Malaysian', '/Australian'].each do |suffix|
        get "/#{locale}/about#{suffix}"
        assert_response :success
        assert_select '#additional', count: 1
        assert_select '#additional', text: heading
        assert_select '#additional + p', text: notice
        assert_select '.nationality-result-card #additional', count: suffix.empty? ? 0 : 1
      end
    end
  end

  test 'the English Guide directs travellers to local authorities without promising extra days' do
    %w[/en/about /en/about/Malaysian /en/about/Australian].each do |path|
      get path
      assert_response :success
      assert_select '#additional + p', text: /does not take these agreements into account.*immigration authority or consulate/
      assert_no_match(/additional 90 days|does (not )?have additional visa waiver agreements/i, response.body)
    end
  end
end
