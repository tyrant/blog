class ApplicationController < ActionController::Base
  include AdminSession
  include RedesignPreview

  NavItem = Struct.new(:key, :label, :path, :children, :options)
  SERIES_QUOTATIONS = 6 # on the series page's "What people say"

  before_action :unstringly_type_nsfw_cookies
  before_action :instanceify_nsfw_cookies
  before_action :init_nav_items
  before_action :render_redesigned_book_page, only: %i[apocalypse phwoar superb supremacy praetorian], if: :redesign?
  before_action :render_redesigned_text_page, only: %i[contact privacy], if: :redesign?

  STR_TO_BOOL = [true, false].map { |b| [b.to_s, b] }.to_h
  COOKIES = [
    { code: 'banish',    name: 'banish_nsfw_completely',   default: false },
    { code: 'mouseover', name: 'unblur_nsfw_on_mouseover', default: true  },
    { code: 'always',    name: 'unblur_nsfw_always',       default: false }
  ]

  def apocalypse
    @show_other_books = false
    all_bgs = ['1-phwoar', '2-superb', '3-supremacy', '4-praetorian']
    @random_cover_image = "#{all_bgs.sample}-web-bg-only.jpg"
  end

  def phwoar
    @show_other_books = true
  end

  def superb
    @show_other_books = true
  end

  def supremacy
    @show_other_books = true
  end
  
  def praetorian
    @show_other_books = true
  end

  def contact
  end

  private

  # The redesign renders the series and part pages from BookPart, ahead of the
  # classic actions and their per-shop link lists.
  def render_redesigned_book_page
    @wide_bg = true
    @parts = BookPart.all
    if action_name == "apocalypse"
      @novel_quotations = SubstackQuotation.for_reviews_page("novels").limit(SERIES_QUOTATIONS)
      return render("redesign/books/series")
    end

    @part = BookPart.find(action_name)
    @review = SubstackQuotation.for_reviews_page("novels").reorder(Arel.sql("RANDOM()")).first
    @review_spot = @review&.reviews_spot("novels")
    render "redesign/books/part"
  end

  def render_redesigned_text_page
    @wide_bg = true
    render "redesign/pages/#{action_name}"
  end

  # Our three NSFW-visibility-options cookies are all boolean. But cookies are
  # stringly typed. Convert all three, 'true'/'false', to true/false.
  def unstringly_type_nsfw_cookies
    COOKIES.each do |cookie|
      STR_TO_BOOL.each do |str, bool|
        request.cookies[cookie[:name]] = bool if request.cookies[cookie[:name]] == str
      end
    end
  end

  # Generate a list of all COOKIES values, each mapping either to this request's
  # incoming actual cookie values, or reverting to cookie[:default] if absent.
  def instanceify_nsfw_cookies
    @nsfw_options = COOKIES.map do |cookie|
      [ cookie[:code], request.cookies.fetch(cookie[:name], cookie[:default]) ]
    end.to_h
  end

  def init_nav_items
    @nav_items = [
      NavItem.new(
        'books',
        'BOOKS',
        apocalypse_path,
        [
          NavItem.new(
            'apocalypse',
            'The Sex Commandos Thwart The Third Vaginal Apocalypse',
            apocalypse_path,
            [
              NavItem.new('phwoar', 'Part 1/6: The Knights of Raw Phwoar', phwoar_path),
              NavItem.new('superb', 'Part 2/6: The Soviet Sluts Superb', superb_path),
              NavItem.new('supremacy', 'Part 3/6: The Cervical Supremacy', supremacy_path),
              NavItem.new('praetorian', 'Part 4/6: The Praetorian Prostitutes', praetorian_path)
            ]
          )
        ]
      ),
      NavItem.new(
        'blog',
        'BLOG',
        comfy_blog_posts_path,
        Tag.public_names.order(:name).map do |tag|
          NavItem.new(
            tag.name.parameterize,
            tag.name,
            comfy_blog_posts_path(category: tag.name)
          )
        end
      ),
      NavItem.new(
        'contact',
        "'Sup d00d",
        contact_path,
        nil,
        { lowercase: true }
      )
    ]
  end
end
