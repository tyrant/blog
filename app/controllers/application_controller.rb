class ApplicationController < ActionController::Base
  include AdminSession
  include RedesignPreview

  NavItem = Struct.new(:key, :label, :path, :children, :options)

  before_action :unstringly_type_nsfw_cookies
  before_action :instanceify_nsfw_cookies
  before_action :init_nav_items
  before_action :init_amazon_tlds, only: [:phwoar, :superb, :supremacy, :praetorian]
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
    @amazon = 'B0CKBRWKC3'
    @non_amazons = [{
      url: 'https://play.google.com/store/books/details/Mikey_Clarke_The_Sex_Commandos_Thwart_The_Third_Va?id=oivcEAAAQBAJ',
      img: 'google-play.png'
    }, {
      url: 'https://books.apple.com/nz/book/the-sex-commandos-thwart-the-third-vaginal-apocalypse/id6468569184',
      img: 'apple-books.png'
    }, {
      url: 'https://www.barnesandnoble.com/w/1144217726',
      img: 'barnes_and_noble.png'
    }, {
      url: 'https://www.kobo.com/nz/en/ebook/the-sex-commandos-thwart-the-third-vaginal-apocalypse',
      img: 'rakutenkobo.png'
    }, {
      url: 'https://www.everand.com/book/675241188',
      img: 'logo-everand-2x.png'
    }, {
      url: 'https://www.24symbols.com/book/english/mikey-clarke/?id=4564179',
      img: '24symbols.png'
    }, {
      url: 'https://books.rakuten.co.jp/rk/433d4edd900b3c52b18dc25f4a077cae/',
      img: 'rakuten_jp_logo_header.png'
    }, {
      url: 'https://kk.bookmate.com/books/PPZnTTOA',
      img: 'bookmate2.png'
    }, {
      url: 'https://www.booktopia.com.au/the-sex-commandos-thwart-the-third-vaginal-apocalypse-mikey-clarke/ebook/9798890082770.html',
      img: 'booktopia-logo-positive.png'
    }]
  end

  def superb
    @show_other_books = true
    @amazon = 'B0CNXPRP6R'
    @non_amazons = [{
      url: 'https://play.google.com/store/books/details/Mikey_Clarke_The_Sex_Commandos_Thwart_The_Third_Va?id=nGLlEAAAQBAJ',
      img: 'google-play.png'
    }, {
      url: 'https://books.apple.com/nz/book/id6473009270',
      img: 'apple-books.png'
    }, {
      url: 'https://www.barnesandnoble.com/w/the-sex-commandos-thwart-the-third-vaginal-apocalypse-mikey-clarke/1144406893?ean=2940167623583',
      img: 'barnes_and_noble.png'
    }, {
      url: 'https://www.kobo.com/nz/en/ebook/the-sex-commandos-thwart-the-third-vaginal-apocalypse-1',
      img: 'rakutenkobo.png'
    }, {
      url: 'https://www.everand.com/book/686942507/The-Sex-Commandos-Thwart-The-Third-Vaginal-Apocalypse-Part-2-6-The-Soviet-Sluts-Superb',
      img: 'logo-everand-2x.png'
    }, {
      url: 'https://www.24symbols.com/book/english/mikey-clarke/the-sex-commandos-thwart-the-third-vaginal-apocalypse---part-2-6-the-soviet-sluts-superb?id=4606234',
      img: '24symbols.png'
    }, {
      url: 'https://books.rakuten.co.jp/rk/47c27c2f87c537ae8376abd6a31a4893/',
      img: 'rakuten_jp_logo_header.png'
    }, {
      url: 'https://kk.bookmate.com/books/vzDvMUQ3',
      img: 'bookmate2.png'
    }, {
      url: 'https://www.booktopia.com.au/the-sex-commandos-thwart-the-third-vaginal-apocalypse-mikey-clarke/ebook/6610000492497.html',
      img: 'booktopia-logo-positive.png'
    }]
  end

  def supremacy
    @show_other_books = true
    @amazon = 'B0CTHHZM15'
    @non_amazons = [{
      url: 'https://play.google.com/store/books/details/Mikey_Clarke_The_Sex_Commandos_Thwart_The_Third_Va?id=Zz_xEAAAQBAJ',
      img: 'google-play.png'
    }, {
      url: 'https://books.apple.com/nz/book/the-sex-commandos-thwart-the-third-vaginal-apocalypse/id6476866040',
      img: 'apple-books.png'
    }, {
      url: 'https://www.barnesandnoble.com/w/the-sex-commandos-thwart-the-third-vaginal-apocalypse-mikey-clarke/1144744255?ean=2940168047364',
      img: 'barnes_and_noble.png'
    }, {
      url: 'https://www.kobo.com/nz/en/ebook/the-sex-commandos-thwart-the-third-vaginal-apocalypse-2',
      img: 'rakutenkobo.png'
    }, {
      url: 'https://www.everand.com/book/702129151/The-Sex-Commandos-Thwart-The-Third-Vaginal-Apocalypse-Part-3-6-The-Cervical-Supremacy',
      img: 'logo-everand-2x.png'
    }, {
      url: 'https://www.24symbols.com/book/english/mikey-clarke/the-sex-commandos-thwart-the-third-vaginal-apocalypse---part-3-6-the-cervical-supremacy?id=4653266',
      img: '24symbols.png'
    }, {
      url: 'https://books.rakuten.co.jp/rk/0c8271b63edc34169c6efc4ef60fc39a/',
      img: 'rakuten_jp_logo_header.png'
    }, {
      url: 'https://kk.bookmate.com/books/CWGRBSAT',
      img: 'bookmate2.png'
    }, {
      url: 'https://www.booktopia.com.au/the-sex-commandos-thwart-the-third-vaginal-apocalypse-mikey-clarke/ebook/6610000516087.html',
      img: 'booktopia-logo-positive.png'
    }]
  end
  
  def praetorian
    @show_other_books = true
    @amazon = 'B0D88MR374'
    @non_amazons = [{
      url: 'https://play.google.com/store/books/details/Mikey_Clarke_The_Sex_Commandos_Thwart_The_Third_Va?id=skgQEQAAQBAJ',
      img: 'google-play.png'
    }, {
      url: 'https://books.apple.com/nz/book/the-sex-commandos-thwart-the-third-vaginal/id6504763043',
      img: 'apple-books.png'
    }, {
      url: 'https://www.barnesandnoble.com/w/the-sex-commandos-thwart-the-third-vaginal-apocalypse-part-4-6-mikey-clarke/1145886676?ean=2940168133104',
      img: 'barnes_and_noble.png'
    }, {
      url: 'https://www.kobo.com/nz/en/ebook/the-sex-commandos-thwart-the-third-vaginal-apocalypse-part-4-6',
      img: 'rakutenkobo.png'
    }, {
      url: 'https://www.everand.com/book/744896872/The-Sex-Commandos-Thwart-The-Third-Vaginal-Apocalypse-part-4-6-The-Praetorian-Prostitutes',
      img: 'logo-everand-2x.png'
    }, {
      url: 'https://www.24symbols.com/book/english/mikey-clarke/the-sex-commandos-thwart-the-third-vaginal-apocalypse-part-4-6---the-praetorian-prostitutes?id=4770213',
      img: '24symbols.png'
    }, {
      url: 'https://books.rakuten.co.jp/rk/d1cb253a0ed438dca2f7d440f44a193a/',
      img: 'rakuten_jp_logo_header.png'
    }, {
      url: 'https://kk.bookmate.com/books/efUCrhsm',
      img: 'bookmate2.png'
    }, {
      url: 'https://www.booktopia.com.au/the-sex-commandos-thwart-the-third-vaginal-apocalypse-part-4-6-mikey-clarke/ebook/6610000601967.html',
      img: 'booktopia-logo-positive.png'
    }]
  end

  def contact
  end

  private

  # The redesign renders the series and part pages from BookPart, ahead of the
  # classic actions and their per-shop link lists.
  def render_redesigned_book_page
    @wide_bg = true
    @parts = BookPart.all
    return render("redesign/books/series") if action_name == "apocalypse"

    @part = BookPart.find(action_name)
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

  def init_amazon_tlds
    @amazon_tlds = %w(.com .es .com.br .de .co.jp .ca .com.au .fr .co.uk .it .com.mx .nl)
  end
end
