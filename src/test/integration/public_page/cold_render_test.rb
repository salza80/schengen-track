require 'test_helper'

# A cold Rails process must serve shared pages and passport answers without waking PostgreSQL.
class PublicPageColdRenderTest < ActionDispatch::IntegrationTest
  PUBLIC_HTML_SUFFIXES = [
    '',
    '/about',
    '/about/American',
    '/about/Georgian',
    '/about/Ukrainian',
    '/blog/extended-schengen-stay',
    '/disclaimer',
    '/privacy',
    '/datadeletion',
    '/visits',
    '/days?year=2027'
  ].freeze

  PUBLIC_DOCUMENT_PATHS = %w[
    /api/docs
    /openapi.json
    /robots.txt
    /llms.txt
    /llms-full.txt
    /sitemap.xml
    /ads.txt
  ].freeze

  test 'every public cacheable page renders without SQL on cold model metadata' do
    public_html_paths.each do |path|
      assert_cold_render_without_sql(path)
    end
  end

  test 'every public cacheable document is served without SQL' do
    PUBLIC_DOCUMENT_PATHS.each do |path|
      assert_cold_render_without_sql(path)
    end
  end

  test 'cold passport answers are shared without SQL or cookies across locales' do
    locale_prefixes.product(%w[NZ GE GB-BOTC CN]).each do |prefix, code|
      assert_cold_render_without_sql("#{prefix}/about/answers/#{code}")
      assert_nil response.headers['Set-Cookie']
      assert_includes response.headers['Cache-Control'], 'public'
      assert_includes response.headers['Cache-Control'], 's-maxage='
      assert_equal 'noindex', response.headers['X-Robots-Tag']
      assert_select '.passport-result-card[data-passport=?]', code
    end
  end

  test 'cold passport lookup redirects preserve locale without SQL or shared caching' do
    locale_prefixes.each do |prefix|
      assert_cold_render_without_sql("#{prefix}/passport-lookup?code=UA", status: :found)
      assert_redirected_to "#{prefix}/about/Ukrainian"
      assert_includes response.headers['Cache-Control'], 'no-store'
      assert_nil response.headers['Set-Cookie']
    end
  end

  private

  def locale_prefixes
    [''] + I18n.available_locales.map { |locale| "/#{locale}" }
  end

  def public_html_paths
    locale_prefixes.product(PUBLIC_HTML_SUFFIXES).map do |prefix, suffix|
      path = "#{prefix}#{suffix}"
      path.empty? ? '/' : path
    end
  end

  def assert_cold_render_without_sql(path, status: :success)
    reset!
    reset_model_metadata!
    CountryCatalog.reset!
    PassportCatalog.reset!

    queries = capture_database_queries { get path }

    assert_response status, "expected #{path} to return #{status}"
    assert_empty queries, "expected #{path} to render without SQL, got:\n#{queries.join("\n")}"
  end

  def reset_model_metadata!
    Rails.application.eager_load!
    ApplicationRecord.descendants.reject(&:abstract_class?).each(&:reset_column_information)
  end
end
