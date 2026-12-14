

class BlogsController < ApplicationController
  include PublicPage

  # Blog posts registry; display order is determined by publication date.
  BLOG_POSTS = [
    {
      slug: 'cyprus-schengen-2027',
      published_date: Date.new(2026, 12, 6),
      modified_date: Date.new(2026, 12, 14),
      reading_time: 5,
      title_key: 'blog.cyprusSchengen.title',
      description: -> { I18n.t('blog.cyprusSchengen.meta_description') },
      hero_image: 'cyprus-coast.jpg',
      hero_alt_key: 'blog.cyprusSchengen.hero_alt',
      hero_credit: lambda {
        {
          credit_label: 'kallerna / Wikimedia Commons',
          credit_url: 'https://commons.wikimedia.org/wiki/File:Cape_Greco_view_1.jpg',
          license_label: 'CC BY-SA 4.0',
          license_url: 'https://creativecommons.org/licenses/by-sa/4.0/',
          credit_note: I18n.t('blog.cyprusSchengen.hero_credit')
        }
      },
      citations: [
        ApplicationController::CYPRUS_SCHENGEN_READINESS_SOURCE_URL,
        ApplicationController::CYPRUS_SCHENGEN_PARLIAMENT_SOURCE_URL,
        ApplicationController::SCHENGEN_COUNCIL_SOURCE_URL,
        ApplicationController::SCHENGEN_AREA_SOURCE_URL,
        ApplicationController::CYPRUS_VISA_SOURCE_URL,
        ApplicationController::ETIAS_OVERVIEW_SOURCE_URL
      ]
    },
    {
      slug: 'extended-schengen-stay',
      published_date: Date.new(2026, 12, 4),
      modified_date: Date.new(2026, 12, 14),
      reading_time: 8,
      title_key: 'blog.extendedTravel.title',
      description: -> { I18n.t('blog.extendedTravel.meta_description') },
      hero_image: 'switzerland.jpg',
      hero_alt_key: 'blog.extendedTravel.hero_alt'
    }
  ].freeze
  
  def index
    @blog_posts = blog_posts_for_locale
    @meta_title = "#{t('blog.index.heading')} | #{t('common.schengen_calculator')}"
    @meta_description = t('blog.index.meta_description')
    @og_site_name = I18n.t('common.schengen_calculator')
    @json_ld_data = [blog_index_schema]
  end

  def show
    @blog_posts = blog_posts_for_locale
    @current_slug = params[:slug]
    @current_post = @blog_posts.find { |post| post[:slug] == @current_slug }
    return head :not_found unless @current_post

    set_blog_meta_tags(@current_slug)
    render "blogs/#{@current_slug}", layout: 'application'
  end

  private
  
  def blog_posts_for_locale
    BLOG_POSTS.sort_by { |post| [-post.fetch(:published_date).jd, post.fetch(:slug)] }.map do |post|
      post.merge(
        title: I18n.t(post[:title_key]),
        description: post.fetch(:description).call,
        hero_alt: I18n.t(post.fetch(:hero_alt_key)),
        hero_credit: post[:hero_credit]&.call
      )
    end
  end

  def blog_index_schema
    index_url = canonical_url(seo_canonical_path)
    locale_param = I18n.locale == I18n.default_locale ? nil : I18n.locale

    {
      "@context" => "https://schema.org",
      "@type" => "Blog",
      "@id" => "#{index_url}#blog",
      "url" => index_url,
      "name" => I18n.t('blog.index.heading'),
      "description" => @meta_description,
      "inLanguage" => I18n.locale.to_s,
      "publisher" => organization_schema(include_logo: true),
      "blogPost" => @blog_posts.map do |post|
        post_url = canonical_url(blog_path(locale: locale_param, slug: post.fetch(:slug)))
        published_date = post.fetch(:published_date)
        modified_date = post.fetch(:modified_date, published_date)

        {
          "@type" => "BlogPosting",
          "@id" => "#{post_url}#article",
          "url" => post_url,
          "headline" => post.fetch(:title),
          "description" => post.fetch(:description),
          "image" => canonical_asset_url(post.fetch(:hero_image)),
          "datePublished" => published_date.iso8601,
          "dateModified" => modified_date.iso8601,
          "author" => organization_schema
        }
      end
    }
  end

  def set_blog_meta_tags(slug)
    article_url = canonical_url(seo_canonical_path)
    hero_image = @current_post.fetch(:hero_image)

    @meta_description = @current_post.fetch(:description)
    @meta_title = @current_post.fetch(:title)
    @og_image_width = 1344
    @og_image_height = 756
    @og_type = 'article'
    # Use full URL for og:image (required for Facebook)
    image_path = view_context.asset_path(hero_image)
    @og_image = "https://#{request.host_with_port}#{image_path}"
    @og_site_name = I18n.t('common.schengen_calculator')
    published_date = @current_post.fetch(:published_date)
    modified_date = @current_post.fetch(:modified_date, published_date)
    @article_published_time = "#{published_date.iso8601}T00:00:00Z"
    @article_modified_time = "#{modified_date.iso8601}T00:00:00Z"

    @json_ld_data = [
      {
        "@context" => "https://schema.org",
        "@type" => "BlogPosting",
        "@id" => "#{article_url}#article",
        "mainEntityOfPage" => {
          "@type" => "WebPage",
          "@id" => article_url
        },
        "headline" => @meta_title,
        "description" => @meta_description,
        "image" => canonical_asset_url(hero_image),
        "author" => organization_schema,
        "publisher" => organization_schema(include_logo: true),
        "datePublished" => published_date.iso8601,
        "dateModified" => modified_date.iso8601,
        "inLanguage" => I18n.locale.to_s,
        "citation" => @current_post.fetch(:citations, BLOG_OFFICIAL_SOURCE_URLS)
      }
    ]

    if slug == 'cyprus-schengen-2027'
      @json_ld_data << cyprus_faq_schema(article_url)
    end
  end

  def cyprus_faq_schema(article_url)
    {
      "@context" => "https://schema.org",
      "@type" => "FAQPage",
      "@id" => "#{article_url}#faq",
      "inLanguage" => I18n.locale.to_s,
      "mainEntity" => %w[q1 q2 q3 q4].map do |key|
        {
          "@type" => "Question",
          "name" => I18n.t("blog.cyprusSchengen.faq.#{key}.question"),
          "acceptedAnswer" => {
            "@type" => "Answer",
            "text" => I18n.t("blog.cyprusSchengen.faq.#{key}.answer")
          }
        }
      end
    }
  end

end
