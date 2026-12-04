require 'test_helper'

class BlogsTest < ActionDispatch::IntegrationTest
  test 'blog link works' do
    visit blog_path(locale: :en, slug: 'extended-schengen-stay')

    assert has_content?('How to Stay in Europe Longer Than 90 Days'), "Should show new blog title"
    click_link 'Get started with the Schengen Calculator'
    assert has_content?(I18n.t('visits.travel_record', locale: :en))
  end

  test 'blog structured data renders as a JSON-LD object array' do
    get blog_path(locale: :en, slug: 'extended-schengen-stay')

    assert_response :success

    blog_schema_document = json_ld_documents.find do |document|
      document.is_a?(Array) && document.any? { |item| item['@type'] == 'BlogPosting' }
    end

    assert blog_schema_document, 'Expected BlogPosting JSON-LD to be rendered in an array'
    assert_equal 1, blog_schema_document.count { |item| item['@type'] == 'BlogPosting' }

    article_schema = blog_schema_document.find { |item| item['@type'] == 'BlogPosting' }
    assert_equal 'https://schengen-calculator.com/blog/extended-schengen-stay#article', article_schema['@id']
    assert_equal 'https://schengen-calculator.com/blog/extended-schengen-stay', article_schema.dig('mainEntityOfPage', '@id')
    assert_select 'link[rel="canonical"][href="https://www.example.com/blog/extended-schengen-stay"]', count: 1
    assert_select 'meta[property="og:url"][content="https://www.example.com/blog/extended-schengen-stay"]', count: 1
  end

  test 'the rolling-window example and republished date render in every locale' do
    I18n.available_locales.each do |locale|
      get blog_path(locale: locale, slug: 'extended-schengen-stay')
      assert_response :success
      assert_select 'article time[datetime="2026-12-04"]', text: I18n.l(Date.new(2026, 12, 4), locale: locale, format: :long).squish
      assert_select '.info-box p', text: I18n.t('blog.extendedTravel.understanding90Content', locale: locale)
      assert_select 'meta[property="article:published_time"][content="2026-12-04T00:00:00Z"]'
      assert_select 'meta[property="article:modified_time"][content="2026-12-04T00:00:00Z"]'
      article = json_ld_documents.flatten.find { |item| item['@type'] == 'BlogPosting' }
      assert_equal '2026-12-04', article.fetch('datePublished')
      assert_equal '2026-12-04', article.fetch('dateModified')
    end
  end

  private

  def json_ld_documents
    Nokogiri::HTML(response.body).css('script[type="application/ld+json"]').map do |script|
      JSON.parse(script.text)
    end
  end
end
