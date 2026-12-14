require 'test_helper'

class SitemapsTest < ActionDispatch::IntegrationTest
  test 'the index and localized sitemaps reflect the current guide and article dates' do
    index = sitemap_dates('/sitemap.xml', 'sitemap')
    I18n.available_locales.each do |locale|
      path = "/sitemap-#{locale}.xml"
      pages = sitemap_dates(path, 'url')
      assert_operator index.fetch(path), :>=, pages.values.max, path

      prefix = locale == I18n.default_locale ? '' : "/#{locale}"
      assert_includes pages, "#{prefix}/blog"
      { '/blog/cyprus-schengen-2027' => 'BlogPosting', '/about' => 'AboutPage', '/blog/extended-schengen-stay' => 'BlogPosting' }.each do |suffix, type|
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
    namespace = { 'sm' => 'http://www.sitemaps.org/schemas/sitemap/0.9' }
    field_order = entry == 'url' ? %w[loc lastmod changefreq priority] : %w[loc lastmod]
    xml.xpath("//sm:#{entry}", namespace).each_with_object({}) do |node, dates|
      location = URI(node.at_css('loc').text).path
      fields = node.xpath('sm:*', namespace).map(&:name)
      assert_equal field_order & fields, fields, "Field order for #{location} in #{path}"
      lastmod = node.at_css('lastmod')
      dates[location] = Date.iso8601(lastmod.text) if lastmod
    end
  end
end
