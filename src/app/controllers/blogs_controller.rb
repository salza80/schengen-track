

class BlogsController < ApplicationController
  include PublicPage

  # Blog posts registry; display order is determined by publication date.
  BLOG_POSTS = [
    {
      slug: 'cyprus-schengen-2027',
      published_date: Date.new(2026, 12, 14),
      modified_date: Date.new(2026, 12, 14),
      reading_time: 5,
      title_key: 'blog.cyprusSchengen.title',
      description_key: 'blog.cyprusSchengen.meta_description',
      hero_image: 'cyprus-coast.jpg',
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
      modified_date: Date.new(2026, 12, 5),
      reading_time: 8,
      title_key: 'blog.extendedTravel.title',
      description_key: 'blog.extendedTravel.introduction',
      hero_image: 'switzerland.jpg'
    }
  ].freeze
  
  def index
    @blog_posts = blog_posts_for_locale
    
    # Redirect to most recent post
    if @blog_posts.any?
      redirect_to blog_path(locale: I18n.locale, slug: @blog_posts.first[:slug])
    else
      render plain: 'No blog posts available', status: :not_found
    end
  end

  def show
    @blog_posts = blog_posts_for_locale
    @current_slug = params[:slug]
    @current_post = @blog_posts.find { |post| post[:slug] == @current_slug }
    
    # Set blog-specific meta tags
    set_blog_meta_tags(@current_slug)
    
    render "blogs/#{@current_slug}", layout: 'application'
  rescue ActionView::MissingTemplate
    render file: 'public/404.html', status: :not_found
  end
  
  private
  
  def blog_posts_for_locale
    BLOG_POSTS.sort_by { |post| [-post.fetch(:published_date).jd, post.fetch(:slug)] }.map do |post|
      post.merge(
        title: I18n.t(post[:title_key]),
        description: I18n.t(post[:description_key]).truncate(160)
      )
    end
  end
  
  def set_blog_meta_tags(slug)
    return unless @current_post

    article_url = canonical_url(seo_canonical_path)
    hero_image = @current_post.fetch(:hero_image)

    @meta_description = I18n.t(@current_post[:description_key]).truncate(160)
    @meta_title = I18n.t(@current_post[:title_key])
    @og_type = 'article'
    @og_url = "https://#{request.host_with_port}#{seo_canonical_path}"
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
