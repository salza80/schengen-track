# frozen_string_literal: true

require 'erb'
require 'nokogiri'

class CountryCatalog
  class SitemapGenerator
    def self.generate!(output: Rails.public_path)
      origin = ApplicationController::CANONICAL_SITE_URL
      date = AboutController::GUIDE_MODIFIED.iso8601
      dates = {}
      I18n.available_locales.each do |locale|
        filename = "sitemap-#{locale}.xml"
        prefix = locale == I18n.default_locale ? '' : "/#{locale}"
        entries = PassportCatalog.all(locale: locale).reject(&:freedom_of_movement).sort_by(&:code).map do |passport|
          url = "#{origin}#{prefix}/about/#{ERB::Util.url_encode(passport.guide_slug)}"
          "  <url><loc>#{url}</loc><lastmod>#{date}</lastmod></url>"
        end
        xml = render(filename, entries: entries, date: date)
        document = Nokogiri::XML(xml) { |config| config.strict.nonet }
        dates[filename] = document.css('lastmod').map { |node| Date.iso8601(node.text) }.max
        output.join(filename).write(xml)
      end
      output.join('sitemap.xml').write(render('sitemap.xml', dates: dates, origin: origin))
    end

    def self.render(filename, **locals)
      template = Rails.root.join('config', 'sitemaps', "#{filename}.erb")
      ERB.new(template.read, trim_mode: '-').result_with_hash(locals)
    end
    private_class_method :render
  end
end
