require 'test_helper'

class SitemapsTest < ActionDispatch::IntegrationTest
  test 'the index and localized sitemaps reflect the current guide and article dates' do
    index = sitemap_dates('/sitemap.xml', 'sitemap')
    I18n.available_locales.each do |locale|
      path = "/sitemap-#{locale}.xml"
      pages = sitemap_dates(path, 'url')
      assert_equal pages.values.compact.max, index.fetch(path), path

      prefix = locale == I18n.default_locale ? '' : "/#{locale}"
      %w[blog visits days privacy disclaimer datadeletion].each { |route| assert_includes pages, "#{prefix}/#{route}" }
      expected = PassportCatalog.all(locale: locale).filter_map do |passport|
        next if passport.freedom_of_movement

        "#{prefix}/about/#{ERB::Util.url_encode(passport.guide_slug)}"
      end
      assert_equal expected.sort, pages.keys.grep(%r{/about/}).sort, path
      expected.each { |url| assert_equal AboutController::GUIDE_MODIFIED, pages.fetch(url), url }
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

  test 'sitemap eligibility is per passport and excluded Guides remain accessible' do
    pages = sitemap_dates('/sitemap-en.xml', 'url')
    assert_includes pages, '/about/DK-FO'
    refute_includes pages, '/about/DK-GL'

    get '/about/DK-GL'
    assert_response :success
    assert_select '#user_passport_code option[value="DK-GL"][selected]'
    assert_select '.passport-result-card', text: /Freedom of movement/
  end

  test 'a clean build reproduces every published sitemap without prior XML' do
    Dir.mktmpdir do |dir|
      output = Pathname(dir)
      CountryCatalog::SitemapGenerator.generate!(output: output)
      files = I18n.available_locales.map { |locale| "sitemap-#{locale}.xml" } << 'sitemap.xml'
      assert_equal files.sort, output.children.map { |file| file.basename.to_s }.sort
      files.each { |file| assert_equal Rails.public_path.join(file).read, output.join(file).read, file }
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
      uri = URI(node.at_css('loc').text)
      assert_equal "#{ApplicationController::CANONICAL_SITE_URL}#{uri.path}", uri.to_s
      location = uri.path
      refute dates.key?(location), "Duplicate #{location} in #{path}"
      fields = node.xpath('sm:*', namespace).map(&:name)
      assert_equal field_order & fields, fields, "Field order for #{location} in #{path}"
      lastmod = node.at_css('lastmod')
      dates[location] = lastmod && Date.iso8601(lastmod.text)
    end
  end
end
