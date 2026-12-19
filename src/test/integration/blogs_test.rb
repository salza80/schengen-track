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
    expected_details = {
      'ar' => ['١ يناير', '٣١ مارس', '٣٠ يونيو ٢٠٢٦', 'الدخول مرة أخرى'],
      'de' => ['1. Januar', '31. März', '30. Juni 2026', 'erneute Einreise'],
      'en' => ['1 January', '31 March', '30 June 2026', 'permits re-entry'],
      'es' => ['1 de enero', '31 de marzo', '30 de junio de 2026', 'volver a entrar'],
      'fr' => ['1er janvier', '31 mars', '30 juin 2026', 'une nouvelle entrée'],
      'hi' => ['1 जनवरी', '31 मार्च', '30 जून 2026', 'दोबारा प्रवेश'],
      'pt-BR' => ['1º de janeiro', '31 de março', '30 de junho de 2026', 'uma nova entrada'],
      'ru' => ['1 января', '31 марта', '30 июня 2026', 'позволяет повторный въезд'],
      'tr' => ['1 Ocak', '31 Mart', '30 Haziran 2026', 'yeniden girişe'],
      'uk' => ['1 січня', '31 березня', '30 червня 2026', 'повторний вʼїзд'],
      'zh-CN' => ['1月1日', '3月31日', '2026年6月30日', '允许再次入境']
    }

    I18n.available_locales.each do |locale|
      get blog_path(locale: locale, slug: 'extended-schengen-stay')
      assert_response :success
      assert_select 'article time[datetime="2026-12-04"]', text: I18n.l(Date.new(2026, 12, 4), locale: locale, format: :long).squish
      assert_select '.info-box p', count: 1 do |paragraphs|
        expected_details.fetch(locale.to_s).each do |detail|
          assert_includes paragraphs.first.text, detail, "Missing #{detail.inspect} in #{locale} example"
        end
      end
      assert_select 'meta[property="article:published_time"][content="2026-12-04T00:00:00Z"]'
      assert_select 'meta[property="article:modified_time"][content="2026-12-14T00:00:00Z"]'
      article = json_ld_documents.flatten.find { |item| item['@type'] == 'BlogPosting' }
      assert_equal '2026-12-04', article.fetch('datePublished')
      assert_equal '2026-12-14', article.fetch('dateModified')
    end
  end

  test 'cyprus schengen 2027 blog post renders across all locales with BlogPosting and FAQPage JSON-LD' do
    I18n.available_locales.each do |locale|
      get blog_path(locale: locale, slug: 'cyprus-schengen-2027')
      assert_response :success
      assert_select 'article h1.article-title', text: I18n.t('blog.cyprusSchengen.title', locale: locale)
      assert_select 'article time[datetime="2026-12-06"]'
      assert_select 'nav.page-sidebar a[href=?]', blog_path(locale: (locale unless locale == :en), slug: 'extended-schengen-stay')
      assert_select 'nav.page-sidebar a[href=?]', blog_path(locale: (locale unless locale == :en), slug: 'cyprus-schengen-2027')
      assert_select '#faq .landing-faq-list details summary h3', count: 4
      assert_select 'article .article-updated time[datetime="2026-12-14"]'
      assert_select 'article h3.cyprus-highlight', count: 7
      assert_select 'h3.cyprus-highlight + p + figure img[loading=lazy][alt=?]', I18n.t('blog.cyprusSchengen.mosaic_alt', locale: locale)
      assert_select 'figure figcaption a[href="https://creativecommons.org/licenses/by-sa/4.0/"]'
      assert_select '.cyprus-planner-tip a[href=?]', visits_path(locale: locale)
      assert_select 'a[href=?]', ApplicationController::CYPRUS_SCHENGEN_READINESS_SOURCE_URL
      assert_select 'a[href=?]', ApplicationController::CYPRUS_VISA_SOURCE_URL

      schemas = json_ld_documents.flatten
      article = schemas.find { |item| item['@type'] == 'BlogPosting' }
      faq = schemas.find { |item| item['@type'] == 'FAQPage' }
      assert article, "Expected BlogPosting schema for #{locale}"
      assert faq, "Expected FAQPage schema for #{locale}"
      assert_equal '2026-12-06', article.fetch('datePublished')
      assert_equal '2026-12-14', article.fetch('dateModified')
      assert_includes article.fetch('citation'), ApplicationController::CYPRUS_SCHENGEN_READINESS_SOURCE_URL
      assert_equal 4, faq['mainEntity'].length
      assert_nil response.headers['Set-Cookie']
    end
  end

  test 'blog index and sidebar use newest publication date first regardless of registry order' do
    oldest_first = BlogsController::BLOG_POSTS.sort_by { |post| post.fetch(:published_date) }
    newest_first_paths = oldest_first.reverse.map { |post| blog_path(locale: nil, slug: post.fetch(:slug)) }

    stub_const(BlogsController, :BLOG_POSTS, oldest_first) do
      get blog_index_path(locale: :en)
      assert_response :success
      assert_equal newest_first_paths, css_select('article h2 a').map { |link| link['href'] }

      get newest_first_paths.first
      assert_response :success
      assert_select 'nav.page-sidebar ul.page-sidenav > li > a', count: newest_first_paths.size do |links|
        assert_equal newest_first_paths, links.map { |link| link['href'] }
      end
    end
  end

  test 'localized blog directories link directly to canonical articles' do
    I18n.available_locales.each do |locale|
      prefix = locale == I18n.default_locale ? '' : "/#{locale}"
      get "#{prefix}/blog"
      assert_response :success
      assert_select 'h1', text: I18n.t('blog.index.heading', locale: locale)
      assert_select 'p.lead a[href=?]', visits_path(locale: locale), text: I18n.t('common.schengen_calculator', locale: locale)
      assert_select 'section.blog-index-cta a.cta-button[href=?]', visits_path(locale: locale)
      assert_select 'title', text: "#{I18n.t('blog.index.heading', locale: locale)} | #{I18n.t('common.schengen_calculator', locale: locale)}"
      assert_select 'meta[name=description][content=?]', I18n.t('blog.index.meta_description', locale: locale)
      assert_select 'meta[property="og:site_name"][content=?]', I18n.t('common.schengen_calculator', locale: locale)
      assert_select 'link[rel=canonical][href=?]', "https://www.example.com#{prefix}/blog"
      assert_select 'link[hreflang=x-default][href=?]', 'https://www.example.com/blog'
      assert_select 'article picture source[type="image/webp"]', count: 2
      %w[cyprusSchengen extendedTravel].each do |key|
        assert_select 'article picture img[alt=?]', I18n.t("blog.#{key}.hero_alt", locale: locale)
      end
      %w[extended-schengen-stay cyprus-schengen-2027].each do |slug|
        assert_select 'article h2 a[href=?]', "#{prefix}/blog/#{slug}"
      end

      schemas = json_ld_documents.flatten
      blog_schema = schemas.find { |item| item['@type'] == 'Blog' }
      breadcrumbs = schemas.find { |item| item['@type'] == 'BreadcrumbList' }
      assert blog_schema, "Expected Blog JSON-LD schema for #{locale}"
      assert breadcrumbs, "Expected BreadcrumbList JSON-LD schema for #{locale}"
      assert_equal "https://schengen-calculator.com#{prefix}/blog#blog", blog_schema['@id']
      assert_equal 2, blog_schema.fetch('blogPost').size
    end
  end

  test 'share links use canonical article URLs without query parameters' do
    %w[en fr].each do |locale|
      %w[extended-schengen-stay cyprus-schengen-2027].each do |slug|
        get "/#{locale}/blog/#{slug}?utm_source=newsletter"
        canonical = css_select('link[rel=canonical]').first['href']
        assert_select 'main, [role=main]', count: 1
        assert_select 'a.share-btn[aria-label]', count: 3 do |links|
          links.each do |link|
            params = Rack::Utils.parse_query(URI(link['href']).query)
            assert_equal canonical, params['url'] || params['u']
          end
        end
      end
    end
  end

  test 'unregistered templates are not article pages' do
    get '/blog/index'
    assert_response :not_found
  end

  test 'extended stay post links to the Cyprus news near the top' do
    get blog_path(locale: :en, slug: 'extended-schengen-stay')
    assert_select '.intro-section .tip-box a[href=?]', blog_path(locale: nil, slug: 'cyprus-schengen-2027')
  end

  private

  def json_ld_documents
    Nokogiri::HTML(response.body).css('script[type="application/ld+json"]').map do |script|
      JSON.parse(script.text)
    end
  end
end
