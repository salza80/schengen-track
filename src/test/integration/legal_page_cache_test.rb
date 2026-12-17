require 'test_helper'

class LegalPageCacheTest < ActionDispatch::IntegrationTest
  include Devise::Test::IntegrationHelpers

  %w[disclaimer privacy datadeletion].each do |page|
    test "#{page} is cacheable without creating guests or sessions" do
      ["/#{page}", "/fr/#{page}"].each do |path|
        assert_no_difference(['User.count', 'Person.count']) { get path }
        assert_public_page
      end
    end

    test "#{page} excludes signed-in user details and session markup" do
      user = users(:Test1)
      sign_in user
      get "/#{page}"
      assert_public_page
      assert_not_includes response.body, user.full_name
      assert_not_includes response.body, user.email
      assert_select '#personDropdown', count: 0
    end
  end

  test 'legal pages share guest retention wording and use the actual account controls in every locale' do
    I18n.available_locales.each do |locale|
      retention = I18n.t('about.datadeletion.retention', locale: locale)
      %w[datadeletion privacy disclaimer].each do |page|
        get "/#{locale}/#{page}"
        assert_response :success
        assert_select 'main article.legal-page > h1.legal-page-title', count: 1
        assert_select 'main article.legal-page > h2.legal-page-subheading', minimum: 1
        if page == 'disclaimer'
          assert_select 'main a[href=?]', ApplicationController::SHORT_STAY_CALCULATOR_SOURCE_URL
        else
          assert_select 'main p', text: retention, count: 1
        end
        next unless page == 'datadeletion'

        assert_select 'ol.data-deletion-steps + p.legal-note', text: I18n.t('about.datadeletion.conclusion', locale: locale)
        assert_select 'p.legal-note + p', text: I18n.t('about.privacy.uninstall', locale: locale)
        assert_select 'ol.data-deletion-steps > li', count: 5
        %w[common.manage_account my_details_page.delete_account common.delete].each do |key|
          assert_includes css_select('ol.data-deletion-steps').text, I18n.t(key, locale: locale)
        end
      end
    end
  end

  private

  def assert_public_page
    assert_response :success
    assert_includes response.headers['Cache-Control'], 'public'
    assert_includes response.headers['Cache-Control'], 'max-age=0'
    assert_includes response.headers['Cache-Control'], 's-maxage=2592000'
    assert_nil response.headers['Set-Cookie']
    assert_select 'meta[name="csrf-token"]', count: 0
    assert_select 'input[name="authenticity_token"]', count: 0
    assert_select 'ins.adsense-slot', count: 0
    assert_select '#success, #notice', count: 0
  end
end
