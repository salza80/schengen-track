require 'test_helper'

class PublicHeaderBrowserTest < JavascriptIntegrationTest
  test 'cached footer retains the start year after the browser updates the current year' do
    visit '/blog'
    year = page.evaluate_script('new Date().getFullYear()')
    assert_selector '.footer-copyright', text: "2013–#{year}"
  end

  test 'the blog card link does not cover the photo credit' do
    visit '/blog'
    credit = find('article .blog-image-credit a', text: 'kallerna')
    credit.scroll_to(:center)
    assert page.evaluate_script(<<~JS, credit)
      (function(link) {
        const rect = link.getBoundingClientRect();
        return document.elementFromPoint(rect.x + rect.width / 2, rect.y + rect.height / 2) === link;
      })(arguments[0])
    JS
  end

  test 'blog photos open their articles and share links have accessible names' do
    %w[cyprus-schengen-2027 extended-schengen-stay].each do |slug|
      visit '/blog'
      find("article a[href='/blog/#{slug}'] picture img").click
      assert_current_path "/blog/#{slug}"
      assert_equal ['X', 'Facebook', 'LinkedIn'].map { |name| "Share this article (#{name})" },
                   all('.share-btn', count: 3).map { |link| link.native.accessible_name }
      next unless slug == 'cyprus-schengen-2027'

      assert_selector '.info-box + .article-hero .blog-image-credit', text: 'Resized for the web'
      assert_selector '.article-hero + .intro-section .lead', text: 'Sunshine, halloumi'
    end
  end

  [390, 1400].each do |width|
    test "FAQ anchors keep questions below the sticky header at #{width}px" do
      page.driver.browser.execute_cdp('Emulation.setDeviceMetricsOverride', width: width, height: 1000, deviceScaleFactor: 1, mobile: false)
      assert_equal width, page.evaluate_script('window.innerWidth')
      visit '/en/about#faq-q3'
      assert faq_question_clears_header?
      page.execute_script(<<~JS)
        const spacer = document.createElement('div');
        spacer.style.height = '280px';
        document.querySelector('.about-section').prepend(spacer);
      JS
      assert faq_question_clears_header?
      if width == 1400
        visit '/en/about'
        find('.page-sidebar a[href="#faq"]').click
        assert page.evaluate_script(<<~JS)
          document.querySelector('#faq').getBoundingClientRect().top >=
            document.querySelector('nav.navbar').getBoundingClientRect().bottom - 1
        JS
      end
    ensure
      page.driver.browser.execute_cdp('Emulation.clearDeviceMetricsOverride')
    end
  end

  test 'FAQ alignment stops correcting after manual scrolling and history navigation' do
    visit '/en/about'
    visit '/en/about#faq-q3'
    assert faq_question_clears_header?
    page.execute_script("document.documentElement.style.scrollBehavior = 'auto'")
    page.driver.browser.execute_cdp('Input.dispatchMouseEvent', type: 'mouseWheel', x: 300, y: 200, deltaX: 0, deltaY: -600)
    page.execute_script("window.scrollTo({ top: 0, behavior: 'instant' })")
    page.evaluate_async_script(<<~JS)
      const done = arguments[0];
      const spacer = document.createElement('div');
      spacer.style.height = '280px';
      document.querySelector('.about-section').prepend(spacer);
      requestAnimationFrame(() => requestAnimationFrame(done));
    JS
    assert_in_delta 0, page.evaluate_script('window.scrollY'), 1

    page.execute_script("window.scrollTo({ top: 600, behavior: 'instant' })")
    page.evaluate_async_script('const done = arguments[0]; requestAnimationFrame(() => requestAnimationFrame(done));')
    reading_scroll = page.evaluate_script('window.scrollY')
    page.execute_script('document.querySelector(\'.page-sidebar a[href="#length"]\').click()')
    page.evaluate_async_script('const done = arguments[0]; requestAnimationFrame(() => requestAnimationFrame(done));')
    section_scroll = page.evaluate_script('window.scrollY')
    assert_operator section_scroll, :>, 0

    page.go_back
    page.evaluate_async_script('const done = arguments[0]; requestAnimationFrame(() => requestAnimationFrame(done));')
    assert_equal '#faq-q3', page.evaluate_script('window.location.hash')
    assert_in_delta reading_scroll, page.evaluate_script('window.scrollY'), 1

    page.go_forward
    page.evaluate_async_script('const done = arguments[0]; requestAnimationFrame(() => requestAnimationFrame(done));')
    assert_equal '#length', page.evaluate_script('window.location.hash')
    assert_in_delta section_scroll, page.evaluate_script('window.scrollY'), 1
  end

  def faq_question_clears_header?
    page.document.synchronize(5) do
      bounds = page.evaluate_script(<<~JS)
        ({ top: document.querySelector('#faq-q3').getBoundingClientRect().top,
           headerBottom: document.querySelector('nav.navbar').getBoundingClientRect().bottom })
      JS
      unless bounds['top'] >= bounds['headerBottom'] - 1 && bounds['top'] <= bounds['headerBottom'] + 60
        raise Capybara::ExpectationNotMet, "FAQ heading is outside the visible anchor position: #{bounds}"
      end
      true
    end
  end

  test 'anonymous public pages do not request session headers or create accounts' do
    header_script = page.driver.browser.execute_cdp('Page.addScriptToEvaluateOnNewDocument', source: <<~JS).fetch('identifier')
      window.sessionHeaderRequests = [];
      const originalFetch = window.fetch;
      window.fetch = function(input, options) {
        const url = new URL(input instanceof Request ? input.url : input, window.location.href);
        if (url.pathname.endsWith('/session_header')) window.sessionHeaderRequests.push(url.pathname);
        return originalFetch.call(this, input, options);
      };
    JS

    assert_no_difference(['User.count', 'Person.count']) do
      ['/', '/en/about', '/fr/blog/extended-schengen-stay'].each do |path|
        visit path
        assert_selector '#public-user-menu'
        assert_no_selector '#personDropdown'
        page.evaluate_async_script('const done = arguments[0]; requestAnimationFrame(() => requestAnimationFrame(done));')
        assert_empty page.evaluate_script('window.sessionHeaderRequests')
      end
    end
  ensure
    page.driver.browser.execute_cdp('Page.removeScriptToEvaluateOnNewDocument', identifier: header_script) if header_script
  end

  test 'information alerts use the themed info surface treatment' do
    user_login
    users(:Sally).people.where.not(id: people(:sally_person).id).destroy_all
    visit people_path(locale: :en)

    notice = find('.people-info-notice')
    icon = notice.find('.fa-info-circle')
    assert_equal 'rgba(237, 246, 253, 1)', notice.style('background-color')['background-color']
    assert_equal 'none', notice.style('background-image')['background-image']
    assert_equal 'rgba(197, 218, 236, 1)', notice.style('border-top-color')['border-top-color']
    assert_equal 'rgba(7, 93, 168, 1)', icon.style('color')['color']
  end

  test 'calendar uses one consistent summary until the desktop sidebar appears' do
    page.current_window.resize_to(900, 1000)
    user_login
    visit days_path(locale: :en, year: 2014)

    assert page.has_css?('.calendar-status-card', visible: true)
    assert page.has_css?('.calendar-status-card .status-metrics', visible: true)
    assert page.has_css?('.calendar-status-card .mobile-status-person-switcher', visible: true)
    assert page.has_button?('Sally Mclean')
    assert page.has_css?(".mobile-status-person-form[action='#{set_current_person_path(locale: :en, id: people(:sally_person_alt))}']", visible: :all)
    assert page.has_css?('.calendar-status-card .calendar-jump-today', visible: true)
    assert page.has_css?(".planner-switch a[href='#{private_visits_path(locale: :en)}']", visible: true)
    refute page.has_css?('.calendar-sidebar-col', visible: true)

    find('.mobile-status-person-switcher > button').click
    within('.mobile-status-person-switcher .dropdown-menu') do
      click_button 'Sally Alternative'
    end
    assert_selector '.navbar .person-switcher .person-name', text: 'Sally Alternative', visible: :all
    find('.navbar-toggler').click
    assert page.has_css?('.navbar .person-switcher .person-name', text: 'Sally Alternative', visible: true)

    find('#personDropdown').click
    within('.navbar .person-switcher .dropdown-menu') do
      click_button 'Sally Mclean'
    end
    assert page.has_css?('.mobile-status-person-switcher > button', text: 'Sally Mclean', visible: true)

    page.current_window.resize_to(700, 1000)
    assert page.has_css?('.calendar-status-card .status-metrics', visible: true)
    assert page.has_css?('.calendar-status-card .mobile-status-person-switcher', visible: true)
    assert page.has_css?('.calendar-status-card .calendar-jump-today', visible: true)
    assert page.has_css?(".planner-switch a[href='#{private_visits_path(locale: :en)}']", visible: true)

    page.current_window.resize_to(1200, 1000)
    refute page.has_css?('.calendar-status-card', visible: true)
    assert page.has_css?('.calendar-sidebar-col', visible: true)
  ensure
    page.current_window.resize_to(1400, 1000)
  end

  test 'trips places status first while keeping supporting sidebar content at the bottom' do
    page.current_window.resize_to(900, 1000)
    user_login
    visit visits_path(locale: :en)

    assert page.has_css?('.calendar-status-card', visible: true)
    assert page.has_css?('.calendar-status-card .mobile-status-person-switcher', visible: true)
    assert page.has_button?('Sally Mclean')
    assert page.has_css?('.calendar-status-card a.calendar-jump-today', visible: true)
    assert page.evaluate_script(<<~JS)
      document.querySelector('.calendar-status-card').compareDocumentPosition(
        document.querySelector('.trips-group-card')
      ) & Node.DOCUMENT_POSITION_FOLLOWING
    JS
    refute page.has_css?('.calendar-sidebar-status', visible: true)
    refute page.has_css?('.calendar-sidebar .legend-item', visible: true)
    assert page.has_css?(".calendar-sidebar a[href='https://www.buymeacoffee.com/smclean17d']", visible: true)
    assert page.has_css?(".calendar-sidebar a[href='#{about_path(locale: :en)}']", visible: true)

    page.current_window.resize_to(1200, 1000)
    refute page.has_css?('.calendar-status-card', visible: true)
    assert page.has_css?('.calendar-sidebar-status', visible: true)
    refute page.has_css?('.calendar-sidebar .legend-item', visible: true)
  ensure
    page.current_window.resize_to(1400, 1000)
  end

  test 'data deletion keeps semantic heading levels with one underlined page title' do
    visit '/en/datadeletion'

    title = find('h1.legal-page-title', text: 'Data Deletion Policy')
    subtitle = find('h2.legal-page-subheading', text: 'How to delete your data')
    assert_equal '3px', title.style('border-bottom-width')['border-bottom-width']
    assert_equal '0px', subtitle.style('border-bottom-width')['border-bottom-width']
  end

  test 'header keeps its concise brand and navigation visible at compact desktop widths' do
    page.current_window.resize_to(1280, 1000)
    visit '/en/about'
    assert_equal '19.2px', find('.site-title').style('font-size')['font-size']
    assert_equal '600', find('.site-title').style('font-weight')['font-weight']
    assert_equal '17.6px', find('#navbarContent .nav-tabs .nav-link', match: :first).style('font-size')['font-size']

    page.current_window.resize_to(992, 900)

    I18n.available_locales.each do |locale|
      visit "/#{locale}/about"

      assert_selector '.site-title', exact_text: I18n.t('common.schengen_calculator', locale: locale)
      assert_equal '700', find('.site-title').style('font-weight')['font-weight']
      assert_selector '#navbarContent', visible: true
      assert_no_selector '.navbar-toggler', visible: true
      assert_selector '#navbarContent .nav-tabs .nav-link', count: 3, visible: true
      assert_operator page.evaluate_script('document.documentElement.scrollWidth'),
                      :<=, page.evaluate_script('window.innerWidth'),
                      "Expected the #{locale} header to fit at the expanded breakpoint"

      visit visits_path(locale: locale)
      within('nav.navbar') { assert_link I18n.t('common.login', locale: locale), exact: true }
      assert_operator page.evaluate_script("document.querySelector('nav.navbar').scrollWidth"),
                      :<=, page.evaluate_script('document.documentElement.clientWidth'),
                      "Expected the #{locale} calculator header to fit at the expanded breakpoint"
    end

    page.current_window.resize_to(1279, 900)
    assert_no_selector '#navbarContent .nav-tabs .nav-link i', visible: true

    visit visits_path(locale: :es)
    [991, 720].each do |width|
      page.current_window.resize_to(width, 900)
      toggle = find('.navbar-toggler[aria-expanded="false"]')
      assert_no_selector '#navbarContent', visible: true
      toggle.click
      assert_selector '.navbar-toggler[aria-expanded="true"]'
      within('#navbarContent.show') { assert_link I18n.t('common.login', locale: :es), exact: true }
      assert_operator page.evaluate_script('document.documentElement.scrollWidth'), :<=, width
      toggle.click
      assert_no_selector '#navbarContent', visible: true
    end
  ensure
    page.current_window.resize_to(1400, 1000)
  end

  test 'the Spanish hamburger stays beside the brand and reaches the last link on short screens' do
    [[320, 650], [844, 390]].each do |width, height|
      page.driver.browser.execute_cdp('Emulation.setDeviceMetricsOverride', width: width, height: height, deviceScaleFactor: 1, mobile: false)
      visit blog_path(locale: :es, slug: 'extended-schengen-stay')
      within('nav[aria-label="Navegación principal"]') do
        brand = find('.header-brand').native.rect
        toggle = find('button[aria-label="Abrir o cerrar el menú de navegación"]')
        button = toggle.native.rect
        assert_in_delta brand.y + brand.height / 2, button.y + button.height / 2, 1
        toggle.click
        within('#navbarContent.show .legal-links-mobile') do
          click_link href: datadeletion_path(locale: :es)
        end
      end
      assert_current_path datadeletion_path(locale: :es)
    end
  ensure
    page.driver.browser.execute_cdp('Emulation.clearDeviceMetricsOverride')
  end

  test 'collapsed header aligns navigation, traveler actions, and legal links consistently' do
    page.current_window.resize_to(1400, 1000)
    user_login
    visit '/en/about'
    assert_selector '#public-user-menu #personDropdown', text: 'Sally Mclean'
    page.current_window.resize_to(680, 900)
    visit days_path(locale: :en, year: 2014)

    find('.navbar-toggler').click
    assert_selector '#navbarContent.show', visible: true

    aligned_items = [
      find('#navbarContent .nav-tabs .nav-link', match: :first),
      find('#personDropdown'),
      find(".header-mobile-only a[href='#{new_person_path(locale: :en)}']", visible: true),
      find('.legal-links-mobile a', match: :first)
    ]
    aligned_items.each do |item|
      assert_equal 'left', item.style('text-align')['text-align']
    end
    assert_no_selector '.header-mobile-only > small'

    selector_rect = find('#personDropdown').native.rect
    menu_rect = find('#personDropdown').find(:xpath, '..').native.rect
    assert_in_delta menu_rect.width, selector_rect.width, 1
    assert_equal '0px', find('.person-switcher').style('border-top-width')['border-top-width']
    assert_equal '1px', find('#navbarContent .nav-tabs').style('border-bottom-width')['border-bottom-width']
    assert_equal 'center', find('.header-auth-button', visible: true).style('justify-content')['justify-content']

    page.current_window.resize_to(992, 900)
    visit days_path(locale: :en, year: 2014)
    control_widths_before = page.evaluate_script(<<~JS)
      ({
        selector: document.querySelector('#personDropdown').getBoundingClientRect().width,
        auth: document.querySelector('.header-auth-button').getBoundingClientRect().width
      })
    JS
    assert_operator control_widths_before['selector'], :>=, 100
    assert_operator control_widths_before['selector'], :<=, 220
    assert_equal 'center', find('#personDropdown .person-info').style('text-align')['text-align']
    page.execute_script(<<~JS)
      document.querySelector('#personDropdown .person-name').textContent =
        'Alexandria Catherine Montgomery-Worthington';
      document.querySelector('#personDropdown .person-passport').textContent =
        'Bosnian and Herzegovinian';
    JS
    person_name_metrics = page.evaluate_script(<<~JS)
      (() => {
        const name = document.querySelector('#personDropdown .person-name');
        return {
          clientWidth: name.clientWidth,
          scrollWidth: name.scrollWidth,
          textOverflow: getComputedStyle(name).textOverflow
        };
      })()
    JS
    control_widths_after = page.evaluate_script(<<~JS)
      ({
        selector: document.querySelector('#personDropdown').getBoundingClientRect().width,
        auth: document.querySelector('.header-auth-button').getBoundingClientRect().width
      })
    JS
    assert_in_delta control_widths_before['selector'], control_widths_after['selector'], 0.1
    assert_in_delta control_widths_before['auth'], control_widths_after['auth'], 0.1
    assert_operator person_name_metrics['scrollWidth'], :>, person_name_metrics['clientWidth']
    assert_equal 'ellipsis', person_name_metrics['textOverflow']
    assert_operator page.evaluate_script('document.documentElement.scrollWidth'),
                    :<=, page.evaluate_script('window.innerWidth')

    find('#personDropdown').click
    dropdown_rect = find('.person-switcher .dropdown-menu.show').native.rect
    assert_operator dropdown_rect.x, :>=, 0
    assert_operator dropdown_rect.x + dropdown_rect.width,
                    :<=, page.evaluate_script('window.innerWidth')
  ensure
    page.current_window.resize_to(1400, 1000)
  end

  test 'direct passport guide visits show the answer unless an explicit section is requested' do
    [390, 1400].each do |width|
      page.driver.browser.execute_cdp('Emulation.setDeviceMetricsOverride', width: width, height: 844, deviceScaleFactor: 1, mobile: width == 390)
      visit '/en/about'
      assert_in_delta 0, page.evaluate_script('window.scrollY'), 1
      visit '/en/about/Ukrainian'
      assert_equal '', page.evaluate_script('window.location.hash')
      assert_in_delta 120, page.evaluate_script("document.querySelector('#nationality').getBoundingClientRect().top"), 1
      if width == 1400
        page.evaluate_async_script(<<~JS)
          const done = arguments[0];
          document.querySelector('#how').scrollIntoView({behavior: 'instant'});
          document.querySelector('.about-section').style.paddingBottom = '80px';
          requestAnimationFrame(() => requestAnimationFrame(done));
        JS
        assert_selector '.page-sidebar a.active[href="#how"]'
        find('.page-sidebar a[href="#nationality"]').click
        assert_selector '.page-sidebar a.active[href="#nationality"]'
        page.go_back
        assert_selector '.page-sidebar a.active[href="#how"]'
        assert_equal '', page.evaluate_script('window.location.hash')
      end
      visit '/en/about/Ukrainian#faq-q3'
      assert faq_question_clears_header?
    end
  ensure
    page.driver.browser.execute_cdp('Emulation.clearDeviceMetricsOverride')
  end

  test 'existing Brexit and passport bookmarks still open the relevant guide sections' do
    visit '/en#brexit'
    assert_selector '#faq-q4[open] #brexit'
    assert_in_delta 120, page.evaluate_script("document.querySelector('#brexit').getBoundingClientRect().top"), 1
    visit '/en/about/British#nationality'
    assert_selector '#nationality .passport-result-card'
    assert_in_delta 120, page.evaluate_script("document.querySelector('#nationality').getBoundingClientRect().top"), 1
  end

  test 'selecting a passport keeps the guide positioned on its details' do
    [390, 1400].each do |width|
      page.driver.browser.execute_cdp('Emulation.setDeviceMetricsOverride', width: width, height: 844, deviceScaleFactor: 1, mobile: width == 390)
      visit '/en/about'
      pick_passport 'Ukraine'
      assert_selector '#nationality .passport-conditions'
      assert_equal '/en/about/Ukrainian', page.current_path
      assert_equal '', page.evaluate_script('window.location.hash')
      assert_in_delta 120, page.evaluate_script("document.querySelector('#nationality').getBoundingClientRect().top"), 1
    end
  ensure
    page.driver.browser.execute_cdp('Emulation.clearDeviceMetricsOverride')
  end

  test 'guide highlights the passport section when scrolling or using the sidebar' do
    page.current_window.resize_to(1400, 900)
    %w[/en/about /en/about/Ukrainian].each do |path|
      visit path
      link = '.page-sidebar a[href="#nationality"]'
      assert_selector '#nationality.guide-passport-card'
      %w[length nationality how nationality].each do |section|
        page.execute_script("document.getElementById(arguments[0]).scrollIntoView({behavior: 'instant'})", section)
        assert_selector %(.page-sidebar a.active[aria-current="location"][href="##{section}"])
        assert_selector '.page-sidebar a.active', count: 1
      end
      find('.page-sidebar a[href="#length"]').click
      assert_selector '.page-sidebar a.active[href="#length"]'
      find(link).click
      assert_selector "#{link}.active"
      assert_in_delta 120, page.evaluate_script("document.querySelector('#nationality').getBoundingClientRect().top"), 1
    end
  ensure
    page.current_window.resize_to(1400, 1000)
  end

  test 'how-to steps and FAQ accordions render cleanly with brand blue headings' do
    visit '/en/about'
    assert_selector '.how-to-item', count: 5
    assert_selector '.about-section .guide-info-card h3', text: 'Multiple People:'
    assert_no_selector '.how-to-section h3', text: 'Multiple People:'
    assert_selector 'ol.how-to-section > li:nth-child(3) .step-description p', count: 2
    assert_no_selector '.step-description ul'
    assert_selector '.step-summary + .step-optional', text: '(optional)', count: 2
    assert_selector 'details.faq-item', count: 13
    assert_match(/\Argb(?:a)?\(7, 93, 168(?:, 1)?\)\z/,
                 page.evaluate_script("getComputedStyle(document.querySelector('.how-to-item'), '::before').color"))
    assert_selector '.step-summary', text: 'Choose your passport'
    assert_selector '.step-summary', text: 'Save your trips'

    page.current_window.resize_to(390, 844)
    visit '/ar/about'
    panel = find('.step-description', match: :first)
    assert_operator panel.native.rect.width, :<=, find('.how-to-section').native.rect.width
  ensure
    page.current_window.resize_to(1400, 1000)
  end

  test 'about guide hero sits cleanly below the sticky header across screen sizes' do
    [700, 1400].each do |width|
      page.current_window.resize_to(width, 1000)

      visit '/en/about'
      hero_gap = page.evaluate_script(<<~JS)
        document.querySelector('.guide-hero').getBoundingClientRect().top -
          document.querySelector('.navbar').getBoundingClientRect().bottom
      JS
      assert_operator hero_gap, :>=, 8
    end

    visit '/en/datadeletion'
    legal_page = find('.about-section.legal-page')
    assert_operator legal_page.style('padding-top')['padding-top'].to_i, :>=, 16
    assert_operator legal_page.native.rect.width, :<, page.current_window.size.first
    assert_no_selector '.about-page-section'
  ensure
    page.current_window.resize_to(1400, 1000)
  end

  test 'citizenship label and selector share a row when space allows and wrap on mobile' do
    page.current_window.resize_to(1800, 1000)
    visit '/en/about'
    row = find('.passport-selector')
    label = row.find('label')
    select = row.find('[role=combobox]')
    heading = find('.about-section h4', match: :first)
    assert_equal heading.style('font-size', 'font-weight', 'color'), label.style('font-size', 'font-weight', 'color')
    assert_operator select.native.rect.x, :>, label.native.rect.x
    assert_operator (select.native.rect.y - label.native.rect.y).abs, :<, 20

    page.current_window.resize_to(390, 844)
    assert_operator select.native.rect.y, :>=, label.native.rect.y + label.native.rect.height
    assert_operator select.native.rect.width, :<=, row.native.rect.width
  ensure
    page.current_window.resize_to(1400, 1000)
  end

  test 'citizenship selection remains visible after navigating between passport pages' do
    visit '/en/about'
    pick_passport 'United States'
    assert_current_path '/en/about/American', ignore_query: true
    assert_equal '/en/about/American', page.current_path
    assert_field 'user_passport_code_search', with: 'United States'

    pick_passport 'Australia'
    assert_current_path '/en/about/Australian', ignore_query: true
    assert_field 'user_passport_code_search', with: 'Australia'
    assert_no_text 'Select another country'
    page.go_back
    assert_current_path '/en/about/American'
    assert_field 'user_passport_code_search', with: 'United States'
    assert_selector '.passport-result-card[data-passport=US]'

    assert_no_selector 'option[value="VG"], option[value="VI"]', visible: :all
    pick_passport 'United Kingdom — British Overseas Territories Citizen (BOTC)'
    assert_current_path '/en/about/GB-BOTC', ignore_query: true
    assert_selector 'h1', text: 'British Overseas Territories Citizen'
  end

  test 'invalid calculation links show their alert on the public page' do
    visit '/calculations/invalid-token'
    assert_selector '#public-notices', text: I18n.t('calculation_claim.invalid', locale: :en)
    assert_includes page.text, I18n.t('calculation_claim.invalid', locale: :en)
  end

  test 'anonymous calculator navigation keeps the generic header' do
    visit '/en/about'
    assert_selector '#public-user-menu'
    assert_no_selector '#personDropdown'

    find("nav a[href='/en/visits']", match: :first).click
    assert_equal '/en/visits', page.current_path
    assert_no_selector '#personDropdown'
    assert_selector '.planner-passport-card .fa-globe'
    assert_equal I18n.t('common.select_passport', locale: :en), find('#calculator_passport_selector_search')[:placeholder]
    assert_selector 'a', text: I18n.t('common.login', locale: :en)
    assert_selector "a.btn-add[href='/en/visits?open=trip']", text: I18n.t('visits.add_travel', locale: :en)

    visit '/en/about'
    assert_selector '#public-user-menu'
    assert_no_selector '#personDropdown'
  end

  test 'first trip save replaces anonymous passport selector with person menu' do
    visit '/en/visits'
    assert_no_selector '.calculator-passport-form input[name="authenticity_token"]', visible: :all
    pick_passport 'India', from: 'calculator_passport_selector'
    assert_current_path private_visits_path(locale: :en), ignore_query: true
    assert_field 'calculator_passport_selector_search', with: 'India'

    find('[data-action="add-visit"]', match: :first).click
    assert_selector '#visitModal.show', text: I18n.t('visits.add_record', locale: :en)
    assert_no_selector '#visitModal .passport-step-form'
    fill_in 'visit_entry_date', with: Date.iso8601('2027-01-10')
    fill_in 'visit_exit_date', with: Date.iso8601('2027-01-15')
    choose_visit_country('Germany')
    find('#saveVisitButton').click

    assert_selector '#personDropdown', text: 'Guest User', wait: 10
    assert_equal 'Guest User', find('#personDropdown .person-name').text
    assert_no_selector '#calculator_passport_selector_search'

    assert_no_difference(['User.count', 'Person.count']) do
      visit '/fr/blog/extended-schengen-stay'
      assert_selector '#public-user-menu #personDropdown', text: 'Guest User'
    end
  end

  test 'add trip asks for passport first when no preference was selected' do
    starting_users = User.count
    starting_people = Person.count

    visit '/en/about'
    within 'nav.navbar', match: :first do
      click_link I18n.t('visits.add_travel', locale: :en)
    end
    assert_selector '#visitModal.show', text: I18n.t('common.choose_passport', locale: :en)
    within '#visitModal' do
      pick_passport 'India', from: 'calculator_passport_step'
      click_button I18n.t('common.continue', locale: :en)
    end

    assert_current_path private_visits_path(locale: :en), ignore_query: true, wait: 10
    assert_selector '#visitModal.show', text: I18n.t('visits.add_record', locale: :en), wait: 10
    assert_no_selector '#visitModal .passport-step-form'
    assert_equal starting_users, User.count
    assert_equal starting_people, Person.count

    within '#visitModal' do
      click_button I18n.t('common.cancel', locale: :en)
    end
    assert_equal starting_users, User.count
    assert_equal starting_people, Person.count
  end

  test 'fresh Trips page Add Travel button opens the passport step' do
    visit '/en/visits'

    add_travel_button = find('.empty-state [data-action="add-visit"]', match: :first)
    add_travel_button.click

    assert_selector '#visitModal.show', text: I18n.t('common.choose_passport', locale: :en)
    assert_selector '#visitModal .passport-step-form'
    assert_no_selector '#visitModal form[id^="new_visit"]'

    within '#visitModal' do
      find('button.btn-close').click
    end

    assert_no_selector '#visitModal.show'
    assert_selector '.empty-state [data-action="add-visit"]:focus'
    assert_equal add_travel_button, page.active_element
  end

  test 'calendar passport step preserves viewer month and day hidden by the edge cache' do
    visit '/en/days?year=2027&month=4&day=12'

    # CloudFront forwards only the normalized year to Rails, so the cached
    # form contains blank month/day fields even though they remain in the
    # viewer URL.
    page.execute_script(<<~JS)
      document.querySelector('#visitModal input[name="month"]').value = '';
      document.querySelector('#visitModal input[name="day"]').value = '';
    JS

    find('.day-cell[data-date="2027-04-12"]').click
    assert_selector '#visitModal.show', text: I18n.t('common.choose_passport', locale: :en)

    within '#visitModal' do
      assert_equal '4', find('input[name="month"]', visible: :all).value
      assert_equal '12', find('input[name="day"]', visible: :all).value
      pick_passport 'India', from: 'calculator_passport_step'
      click_button I18n.t('common.continue', locale: :en)
    end

    assert_selector '#visitModal.show', text: I18n.t('visits.add_record', locale: :en), wait: 10
    viewer_params = Rack::Utils.parse_query(URI.parse(page.current_url).query)
    assert_equal({ 'year' => '2027', 'month' => '4', 'day' => '12' }, viewer_params)
  end

  test 'invalid calendar viewer dates do not stop keyboard navigation' do
    visit '/en/days?year=2027&month=%22%5D&day=12'

    page.execute_script(<<~JS)
      document.dispatchEvent(new KeyboardEvent('keydown', { key: 'ArrowLeft', bubbles: true }));
    JS

    assert_current_path '/en/days?year=2026', wait: 10
    navigated_url = URI.parse(page.current_url)
    assert_equal '/en/days', navigated_url.path
    assert_equal({ 'year' => '2026' }, Rack::Utils.parse_query(navigated_url.query))
  end

  test 'person selector closes when a calendar control handles an outside click' do
    user_login
    visit days_path(locale: :en, year: 2014)

    find('#personDropdown').click
    assert_selector '.person-switcher .dropdown-menu.show'
    assert_selector '.person-switcher .dropdown-menu .account-menu-intro', text: 'Sally Mclean'
    assert_selector '.person-switcher .dropdown-menu .account-menu-label', text: /\A#{Regexp.escape(I18n.t('common.traveler_settings', locale: :en))}\z/i
    assert_selector '.person-switcher .dropdown-menu .account-menu-label', text: /\A#{Regexp.escape(I18n.t('common.account_settings', locale: :en))}\z/i
    assert_selector ".person-switcher .dropdown-menu a[href='#{new_person_path(locale: :en)}']"
    assert_selector ".person-switcher .dropdown-menu a[href='#{people_path(locale: :en)}']"
    assert_selector ".person-switcher .dropdown-menu a[href='#{my_details_path(locale: :en)}']"

    first('.day-cell').click
    assert_no_selector '.person-switcher .dropdown-menu.show'
  end

  test 'logout matches outlined actions and the person selector height' do
    user_login
    visit visits_path(locale: :en)

    logout = find('button', text: I18n.t('common.log_out', locale: :en), exact_text: true)
    export = find('a', text: I18n.t('visits.export_to_csv', locale: :en), exact_text: true)
    person_selector = find('#personDropdown')

    assert_equal export.style('background-color', 'border-top-color'),
                 logout.style('background-color', 'border-top-color')
    assert_operator (logout.native.rect.height - person_selector.native.rect.height).abs, :<=, 2
  end

  test 'record tables use themed headers and unstriped white rows' do
    visa_user_login
    visit visits_path(locale: :en)

    assert_selector '.calendar-sidebar .planner-status-head'
    assert_selector '.trips-group-card table.trips-modern-table', minimum: 1

    visit private_visas_path(locale: :en)
    assert_selector '.calendar-sidebar .planner-status-head'
    assert_selector '.visas-group-card table.visas-modern-table', minimum: 1

    visit people_path(locale: :en)

    assert_selector '.calendar-sidebar .planner-status-head'
    assert_selector '.people-group-card table.people-modern-table tbody tr', minimum: 1
    assert_no_selector 'table.responsive-table'
    all('.people-status-badge', minimum: 2).each do |badge|
      assert_operator badge.native.rect.height, :>=, 20
    end

    page.current_window.resize_to(390, 844)
    [people_path(locale: :en), private_visas_path(locale: :en)].each do |path|
      visit path
      assert_selector '.trips-group-card table.trips-modern-table tbody tr', minimum: 1
      overflow = page.evaluate_script('document.documentElement.scrollWidth - document.documentElement.clientWidth')
      assert_operator overflow, :<=, 1
    end
  ensure
    page.current_window.resize_to(1400, 1000)
  end

  test 'calendar day loads the shared visit modal behavior' do
    user_login
    visit days_path(locale: :en, year: 2030)

    day = first('.day-cell.no-travel')
    day.click

    assert_selector '#visitModal.show form[id^="new_visit"]', wait: 10
    within '#visitModal' do
      find('button.btn-close').click
    end
    assert_no_selector '#visitModal.show'
    assert_selector '.day-cell:focus'
    assert_equal day, page.active_element
  end

  test 'people and account pages use the shared delete modal behavior' do
    user_login
    visit people_path(locale: :en)

    person_delete = first('.delete-person-link')
    person_delete.click
    assert_selector '#deleteModal.show'
    within '#deleteModal' do
      click_button I18n.t('common.cancel', locale: :en)
    end
    assert_selector '.delete-person-link:focus'
    assert_equal person_delete, page.active_element

    visit my_details_path(locale: :en)
    account_delete = find('#deleteAccountButton')
    account_delete.click
    assert_selector '#deleteModal.show'
    within '#deleteModal' do
      click_button I18n.t('common.cancel', locale: :en)
    end
    assert_selector '#deleteAccountButton:focus'
    assert_equal account_delete, page.active_element
  end

  test 'trip delete modal restores focus to its trigger' do
    user_login
    visit visits_path(locale: :en)

    delete_link = first('.delete-visit-link')
    delete_link.click
    assert_selector '#deleteModal.show'
    within '#deleteModal' do
      click_button I18n.t('common.cancel', locale: :en)
    end

    assert_no_selector '#deleteModal.show'
    assert_selector '.delete-visit-link:focus'
    assert_equal delete_link, page.active_element
  end

  test 'Trips visa dialog accepts a corrected create and reloads after an edit' do
    visa_user_login
    visit private_visas_path(locale: :en)

    find('[data-action="add-visa"]', match: :first).click
    assert_selector '#visaModal.show form[id^="new_visa"]'

    within '#visaModal' do
      fill_in 'visa_start_date', with: Date.new(2027, 12, 31)
      fill_in 'visa_end_date', with: Date.new(2027, 1, 1)
      fill_in 'visa_no_entries', with: '1'
      find('#saveVisaButton').click
    end

    assert_selector '#visaModal.show .alert-danger', wait: 10
    assert find('#visaModal .alert-danger').visible?

    page.execute_script('window.tripsBeforeSave = true')
    assert_difference('Visa.count', 1) do
      within '#visaModal' do
        fill_in 'visa_end_date', with: Date.new(2028, 1, 1)
        find('#saveVisaButton').click
      end
      wait_for_visa_reload
      assert_selector 'tr', text: '2028', wait: 10
    end
    visa = people(:visa_required_person).visas.find_by!(start_date: Date.new(2027, 12, 31))

    find(".edit-visa-link[data-visa-id='#{visa.id}']").click
    assert_selector '#visaModal.show form[data-type="json"]'
    page.execute_script('window.tripsBeforeSave = true')
    within '#visaModal' do
      fill_in 'visa_no_entries', with: '3'
      find('#saveVisaButton').click
    end
    wait_for_visa_reload
    assert_no_selector '#visaModal.show', wait: 10
    assert_selector 'tr', text: /2028.*3/m, wait: 10
    assert_equal 3, visa.reload.no_entries
  end

  test 'touch calendar shows a day popover on first tap and opens the visit modal on Edit' do
    page.driver.browser.execute_cdp('Emulation.setTouchEmulationEnabled', enabled: true, maxTouchPoints: 1)
    page.current_window.resize_to(390, 844)
    user_login
    visit days_path(locale: :en, year: 2014)
    cell = find('.day-cell.has-travel', match: :first)

    # Dispatch a tap without Selenium moving a mouse over the cell first.
    page.execute_script('arguments[0].click()', cell)
    assert_selector '.calendar-touch-popover .calendar-touch-popover-details', text: 'Days used:'
    assert_selector '.calendar-touch-popover .calendar-touch-edit-btn', text: I18n.t('common.edit')
    assert_no_selector '.tooltip.show'
    assert_no_selector '#visitModal.show'
    find('.calendar-touch-popover .calendar-touch-edit-btn').click
    assert_selector '#visitModal.show form', wait: 10
    assert_no_selector '#calendar-day-info'
    assert_selector '#entry-date-info', text: 'Days used:'
    within('#visitModal') { find('button.btn-close').click }
    assert_no_selector '#visitModal.show'
  ensure
    page.driver.browser.execute_cdp('Emulation.setTouchEmulationEnabled', enabled: false)
    page.current_window.resize_to(1400, 1000)
  end

  test 'calendar status badges retain their semantic colors' do
    user_login
    visit visits_path(locale: :en)
    badge = find('.badge.text-bg-success', match: :first)
    assert_equal 'rgba(232, 245, 217, 1)', badge.style('background-color')['background-color']
    assert_equal 'rgba(31, 77, 46, 1)', badge.style('color')['color']
  end


  test 'a cookie settings control inserted between the columns keeps the desktop ad beside the article' do
    [[1496, :en], [768, :ar], [390, :en]].each do |width, locale|
      page.driver.browser.execute_cdp('Emulation.setDeviceMetricsOverride', width: width, height: 900, deviceScaleFactor: 1, mobile: false)
      visit blog_path(locale: locale, slug: 'extended-schengen-stay')
      article = find('main > .row > .col-md-9')
      ad = find('main > .row > .col-md-3', visible: :all)

      # Google's in-flow shadow host resets the Bootstrap row-child styles.
      page.execute_script(<<~JS, ad)
        const host = document.createElement('div');
        host.id = 'test-cookie-settings';
        host.style.cssText = 'all: initial !important';
        const button = document.createElement('button');
        button.textContent = 'Privacy and cookie settings';
        button.style.width = '322px';
        host.attachShadow({mode: 'open'}).append(button);
        arguments[0].before(host);
      JS
      consent = find('#test-cookie-settings')
      content = article.native.rect
      assert_operator consent.native.rect.y, :>=, content.y + content.height - 1
      if width >= 768
        rail = ad.native.rect
        assert_in_delta content.y, rail.y, 1
        left, right = locale == :ar ? [rail, content] : [content, rail]
        assert_in_delta left.x + left.width, right.x, 1
        assert_operator rail.width, :>, 0
      else
        refute ad.visible?
        available_width = page.evaluate_script('document.documentElement.clientWidth')
        assert_in_delta available_width, content.width, 1
      end
      consent.shadow_root.find('button').click
    end
  ensure
    page.driver.browser.execute_cdp('Emulation.clearDeviceMetricsOverride')
  end

  test 'responsive pages fit and login controls stay readable' do
    ad_script = page.driver.browser.execute_cdp('Page.addScriptToEvaluateOnNewDocument', source: <<~JS).fetch('identifier')
      window.adSlotRequests = [];
      window.adSlotFailures = [];
      window.adLibraryLoaded = false;
      window.adsbygoogle = [];
      const adLibrary = {
        push() {
          const slot = document.querySelector('ins.adsbygoogle:not([data-adsbygoogle-status])');
          if (!slot || slot.getBoundingClientRect().width <= 0) {
            window.adSlotFailures.push(slot ? 'zero-width ad slot' : 'no available ad slot');
            return;
          }
          slot.dataset.adsbygoogleStatus = 'done';
          window.adSlotRequests.push(slot);
        }
      };
      const appendChild = Element.prototype.appendChild;
      Element.prototype.appendChild = function(node) {
        if (node.tagName === 'SCRIPT' && node.src.startsWith('https://pagead2.googlesyndication.com/pagead/js/adsbygoogle.js')) {
          node.removeAttribute('src');
          const result = appendChild.call(this, node);
          queueMicrotask(() => {
            const queuedRequests = window.adsbygoogle;
            window.adsbygoogle = adLibrary;
            queuedRequests.forEach(request => window.adsbygoogle.push(request));
            window.adLibraryLoaded = true;
            node.dispatchEvent(new Event('load'));
          });
          return result;
        }
        return appendChild.call(this, node);
      };
    JS
    [390, 1400].each do |width|
      page.driver.browser.execute_cdp('Emulation.setDeviceMetricsOverride', width: width, height: 1000, deviceScaleFactor: 1, mobile: false)
      assert_equal width, page.evaluate_script('window.innerWidth')
      visit visits_path(locale: :en)
      assert_operator page.evaluate_script('document.documentElement.scrollWidth'), :<=, width
      assert_visible_ads_initialized
      if width == 390
        page.driver.browser.execute_cdp('Emulation.setDeviceMetricsOverride', width: 1400, height: 1000, deviceScaleFactor: 1, mobile: false)
        assert_visible_ads_initialized
        requested_ads = page.evaluate_script('window.adSlotRequests.length')
        page.driver.browser.execute_cdp('Emulation.setDeviceMetricsOverride', width: 390, height: 1000, deviceScaleFactor: 1, mobile: false)
        assert_visible_ads_initialized
        page.driver.browser.execute_cdp('Emulation.setDeviceMetricsOverride', width: 1400, height: 1000, deviceScaleFactor: 1, mobile: false)
        assert_visible_ads_initialized
        assert_equal requested_ads, page.evaluate_script('window.adSlotRequests.length')
        page.driver.browser.execute_cdp('Emulation.setDeviceMetricsOverride', width: width, height: 1000, deviceScaleFactor: 1, mobile: false)
      end
      visit days_path(locale: :en, year: 2027)
      grid = find('.calendar-grid', match: :first)
      assert_equal 7, grid.style('grid-template-columns')['grid-template-columns'].split.size
      assert_operator page.evaluate_script('document.documentElement.scrollWidth'), :<=, width
      assert_visible_ads_initialized
      [about_path(locale: :en), blog_index_path(locale: :en), new_user_session_path(locale: :en)].each do |path|
        visit path
        assert_operator page.evaluate_script('document.documentElement.scrollWidth'), :<=, width
        assert_visible_ads_initialized
      end
    end

    visit new_user_session_path(locale: :en)
    assert_equal 'none', find('.facebook-oauth-form .btn').style('box-shadow')['box-shadow']
    assert_equal 'rgba(255, 255, 255, 1)', find('main input[type="submit"]').style('color')['color'],
                 'Primary submit buttons should use white text for contrast'
    assert_equal 'rgba(7, 93, 168, 1)', find('.header-auth-button').style('color')['color'],
                 'Outlined header auth button should use brand-blue text for contrast'

    checkbox = find('#user_remember_me')
    assert_equal '1px', checkbox.style('border-width')['border-width']
    assert_equal 'rgb(138, 169, 194)', checkbox.style('border-color')['border-color']
    checkbox.check
    assert checkbox.checked?
  ensure
    page.driver.browser.execute_cdp('Page.removeScriptToEvaluateOnNewDocument', identifier: ad_script) if ad_script
    page.driver.browser.execute_cdp('Emulation.clearDeviceMetricsOverride')
    page.current_window.resize_to(1400, 1000)
  end

  def assert_visible_ads_initialized
    result = page.evaluate_async_script(<<~JS)
      const done = arguments[0];
      const deadline = performance.now() + 5000;
      window.dispatchEvent(new Event('mousemove'));
      const check = () => {
        const visibleSlots = Array.from(document.querySelectorAll('ins[data-ad-slot]')).filter(slot =>
          slot.getBoundingClientRect().width > 0 && getComputedStyle(slot).visibility === 'visible');
        const pending = visibleSlots.filter(slot => !slot.dataset.adsbygoogleStatus);
        const settled = visibleSlots.length === 0 ? true : (window.adLibraryLoaded && pending.length === 0);
        if (settled || window.adSlotFailures.length || performance.now() >= deadline) {
          return done({ loaded: window.adLibraryLoaded, visibleCount: visibleSlots.length,
            pending: pending.length, failures: window.adSlotFailures,
            requests: window.adSlotRequests.length, uniqueRequests: new Set(window.adSlotRequests).size });
        }
        requestAnimationFrame(check);
      };
      requestAnimationFrame(check);
    JS
    if result['visibleCount'].positive?
      assert result['loaded'], 'AdSense library did not load when a visible ad slot is present'
    elsif result['requests'].zero?
      assert_not result['loaded'], 'AdSense library should not load when no ad slot is visible'
    end
    assert_empty result['failures']
    assert_equal 0, result['pending'], 'Visible ad slots were not initialized'
    assert_equal result['uniqueRequests'], result['requests'], 'An ad slot was requested more than once'
  end

  test 'outline calendar controls stay flat and mobile status shows compact today action' do
    visit days_path(locale: :en, year: 2027)
    assert_equal 'none', find('.btn-prev-year', match: :first).style('box-shadow')['box-shadow']

    page.current_window.resize_to(390, 1000)
    user_login
    visit days_path(locale: :en, year: 2014)
    assert_selector '.calendar-status-card .calendar-jump-today', count: 1
    assert_no_selector ".calendar-status-card a[href='#{private_visits_path(locale: :en)}']"
  ensure
    page.current_window.resize_to(1400, 1000)
  end

  private

  # Both saves reload the same URL. Wait for the new document before asking
  # Selenium to evaluate the visibility of rows in the replacement table.
  def wait_for_visa_reload
    Selenium::WebDriver::Wait.new(timeout: 10).until do
      page.evaluate_script("!window.tripsBeforeSave && document.readyState !== 'loading'")
    end
  end
end
