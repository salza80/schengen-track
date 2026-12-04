require 'test_helper'

class SitemapsTest < ActionDispatch::IntegrationTest
  test 'the index and localized sitemaps reflect the current guide and article dates' do
    index = sitemap_dates('/sitemap.xml', 'sitemap')
    I18n.available_locales.each do |locale|
      path = "/sitemap-#{locale}.xml"
      pages = sitemap_dates(path, 'url')
      assert_operator index.fetch(path), :>=, pages.values.max, path

      prefix = locale == I18n.default_locale ? '' : "/#{locale}"
      { '/about' => 'AboutPage', '/blog/extended-schengen-stay' => 'BlogPosting' }.each do |suffix, type|
        page_path = "#{prefix}#{suffix}"
        get page_path
        assert_response :success
        documents = css_select('script[type="application/ld+json"]').map { |script| JSON.parse(script.text) }.flatten
        page = documents.find { |item| item['@type'] == type }
        assert_equal Date.iso8601(page.fetch('dateModified')), pages.fetch(page_path), page_path
      end
    end
  end

  private

  def sitemap_dates(path, entry)
    get path
    assert_response :success
    xml = Nokogiri::XML(response.body) { |config| config.strict.nonet }
    xml.xpath("//sm:#{entry}[sm:lastmod]", 'sm' => 'http://www.sitemaps.org/schemas/sitemap/0.9').to_h do |node|
      [URI(node.at_css('loc').text).path, Date.iso8601(node.at_css('lastmod').text)]
    end
  end
end
