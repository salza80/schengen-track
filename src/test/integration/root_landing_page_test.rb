require 'test_helper'

class RootLandingPageTest < ActionDispatch::IntegrationTest
  test 'root landing page renders globe hero, primary CTA, interactive example, and core SEO sections across all locales' do
    I18n.available_locales.each do |locale|
      path = locale == :en ? '/' : "/#{locale}"
      assert_no_difference(['User.count', 'Person.count', 'Visit.count']) { get path }
      assert_response :success

      assert_select 'section.landing-hero h1.landing-hero-title'
      assert_select 'a.landing-btn-primary[href=?]', "/#{locale}/visits?open=trip",
                    text: I18n.t('about.home.primary_cta', locale: locale)
      assert_select 'a[data-returning-cta="true"]', count: 2
      assert_select 'article#example svg.landing-globe'
      assert_select 'article#example button.landing-scenario-btn[data-scenario="limit"].is-active'
      assert_select 'article#example button.landing-scenario-btn[data-scenario="rolloff"]'
      assert_select 'article#example button.landing-scenario-btn', count: 2
      assert_select '#nationality #user_passport_code'
      assert_select '#faq #faq-q3'
      assert_select 'a[href=?]', about_path(locale: locale)
      assert_select 'nav.navbar .nav-item.active', count: 0
      assert_includes response.headers['Cache-Control'], 'public'
      assert_nil response.headers['Set-Cookie']
    end
  end

  test 'root JSON-LD emits WebPage and only visible homepage FAQs while guide keeps AboutPage and all 13 FAQs' do
    get '/'
    assert_response :success
    schemas = css_select('script[type="application/ld+json"]').flat_map { |node| Array.wrap(JSON.parse(node.text)) }
    webpage = schemas.find { |s| s['@type'] == 'WebPage' }
    faq = schemas.find { |s| s['@type'] == 'FAQPage' }
    assert webpage, 'Expected WebPage schema on /'
    assert_equal 1, webpage.dig('breadcrumb', 'itemListElement').length
    assert_equal 6, faq['mainEntity'].length
    visible_questions = css_select('#faq .landing-faq-list details summary h3').map { |node| node.text.strip }
    assert_equal faq['mainEntity'].map { |item| item['name'] }, visible_questions

    # Technical SEO & accessibility basics on /
    assert_includes response.body.byteslice(0, 1024), '<meta charset="UTF-8">'
    assert_select 'a.skip-link[href="#main-content"]'
    assert_select 'main#main-content'
    assert_select 'meta[property="og:image"][content*="og-card"]'
    assert_select 'meta[name="twitter:image"][content*="og-card"]'
    assert_select 'meta[name="twitter:creator"][content="@salza80"]'
    facebook = 'https://www.facebook.com/schengencalculator'
    support = 'https://www.buymeacoffee.com/smclean17d'
    assert_equal [facebook, support], css_select('footer a[href^="https://"]').map { |link| link['href'] }
    assert_select 'footer a[href=?][target="_blank"] i.fa-facebook', facebook
    org = schemas.find { |s| s['@type'] == 'Organization' }
    assert_equal [facebook], org['sameAs']

    get '/en/privacy'
    assert_response :success
    assert_select 'main a[href="https://www.linkedin.com/in/sally-m-15793532"]'
    assert_select 'main a[href="https://x.com/salza80"]'
    assert_select 'main a[href="https://github.com/salza80"]'
    assert_select 'main a[href=?][target="_blank"] img[alt="Buy Me A Coffee"]', support

    get '/en/about'
    assert_response :success
    about_schemas = css_select('script[type="application/ld+json"]').flat_map { |node| Array.wrap(JSON.parse(node.text)) }
    about_page = about_schemas.find { |s| s['@type'] == 'AboutPage' }
    about_faq = about_schemas.find { |s| s['@type'] == 'FAQPage' }
    assert about_page, 'Expected AboutPage schema on /en/about'
    assert_equal 2, about_page.dig('breadcrumb', 'itemListElement').length
    assert_equal 13, about_faq['mainEntity'].length
    assert_select 'details#faq-q8'
    assert_select 'details#faq-q9'
    assert_select 'details#faq-q10'
    assert_select 'details#faq-q11'
    assert_select 'details#faq-q12'
    assert_select 'details#faq-q13'

    get '/en/about/Gibraltarian'
    assert_response :success
    assert_select 'title', text: /Gibraltar.*Schengen Calculator/
  end
end

class RootLandingPageBrowserTest < JavascriptIntegrationTest
  test 'interactive 60+30 globe example updates day count without creating guest trips' do
    assert_no_difference(['User.count', 'Person.count', 'Visit.count']) do
      visit '/'

      assert_selector '#landing-example-metric:not(.is-over)', text: '90 of 90 days'
      assert_selector '#landing-example-over', visible: :hidden

      find('button.landing-exit-btn[data-exit-variant="over"]').click
      assert_selector '#landing-example-metric.is-over', text: '91 of 90 days'
      assert_selector '#landing-example-over', visible: true

      assert_selector '#landing-example-takeaway strong', text: '91 of 90 days'
      find('button.landing-exit-btn[data-exit-variant="ok"]').click
      assert_selector '#landing-example-takeaway strong', text: '90 of 90 days'
      assert_selector '#landing-example-metric:not(.is-over)', text: '90 of 90 days'
      # Right Arrow moves focus and selects the next scenario tab without resizing the hero section
      hero_height_before = page.evaluate_script('Math.round(document.querySelector("section.landing-hero").getBoundingClientRect().height)')
      find('button.landing-scenario-btn[data-scenario="limit"]').send_keys(:arrow_right)
      assert_selector 'button.landing-scenario-btn[data-scenario="rolloff"].is-active:focus'
      assert_selector '#landing-example-metric:not(.is-over)', text: '90 of 90 days'
      assert_selector '#landing-example-over', visible: :hidden
      hero_height_after = page.evaluate_script('Math.round(document.querySelector("section.landing-hero").getBoundingClientRect().height)')
      assert_equal hero_height_before, hero_height_after, 'Switching example tabs should not change the hero section height'

      find('button.landing-scenario-btn[data-scenario="limit"]').click
      assert_selector 'button.landing-scenario-btn[data-scenario="limit"].is-active'

      globe = find('svg.landing-globe.animated-globe.is-interactive')
      toggle = find('.landing-demo-head button.globe-motion-toggle')
      assert_selector 'svg.landing-globe .globe-surface path[d^="M"]'
      assert_selector 'svg.landing-globe .globe-grid path[d^="M"]'
      assert_not globe[:class].include?('is-paused')
      assert_equal 'false', toggle['aria-pressed']

      toggle.click
      assert_selector 'svg.landing-globe.animated-globe.is-interactive.is-paused'
      assert_equal 'true', toggle['aria-pressed']

      # pointercancel must not unpause a paused globe
      page.execute_script(<<~JS)
        const svg = document.querySelector('svg.landing-globe');
        svg.dispatchEvent(new PointerEvent('pointerdown', { pointerId: 1, clientX: 100, clientY: 100, button: 0 }));
        svg.dispatchEvent(new PointerEvent('pointercancel', { pointerId: 1, clientX: 100, clientY: 100 }));
      JS
      assert_selector 'svg.landing-globe.animated-globe.is-interactive.is-paused'

      initial_path = find('svg.landing-globe .globe-surface path')[:d]
      page.driver.browser.action.move_to(globe.native).click_and_hold.move_by(-60, -45).release.perform
      assert_not_equal initial_path, find('svg.landing-globe .globe-surface path')[:d]
      assert_selector 'svg.landing-globe.animated-globe.is-interactive.is-paused'

      toggle.click
      assert_selector 'svg.landing-globe.animated-globe.is-interactive:not(.is-paused)'
      assert_equal 'false', toggle['aria-pressed']
    end
  end

  test 'interactive globe and guide navigation render on guide and planner pages' do
    visit '/en/about'
    assert_selector 'header.guide-hero svg.guide-hero-globe.animated-globe.is-interactive'
    assert_selector '.page-sidebar a[href="#faq"]'

    visit '/en/visits'
    assert_selector '.calendar-sidebar-status .planner-status-head svg.status-card-globe.animated-globe.is-interactive'
  end

  test 'fresh guest primary CTA carries open=trip through passport setup once without saving a trip' do
    assert_no_difference(['Visit.count']) do
      visit '/'
      find('section.landing-hero a.landing-btn-primary').click

      assert_selector '#visitModal.show #calculator_passport_step_search'
      pick_passport 'United Kingdom — British citizen', from: 'calculator_passport_step'
      click_button 'Continue'

      assert_current_path '/en/my/visits', ignore_query: true
      assert_selector '#visitModal.show form[data-visit-form]'
      assert_no_match(/open=trip/, page.current_url)

      find('#visitModal .btn-close').click
      assert_no_selector '#visitModal.show'

      # Returning to /en/visits?open=trip with an active session cookie still forwards open=trip to /en/my/visits
      visit '/en/visits?open=trip'
      assert_current_path '/en/my/visits', ignore_query: true
      assert_selector '#visitModal.show form[data-visit-form]'
      assert_no_match(/open=trip/, page.current_url)
    end
  end

  test 'legacy root FAQ bookmarks redirect to localized guide and expand the linked answer' do
    visit '/#faq-q5'
    assert_current_path '/en/about', ignore_query: true
    assert_equal '#faq-q5', page.evaluate_script('window.location.hash')
    assert_selector 'details#faq-q5[open]'

    visit '/de#faq-q5'
    assert_current_path '/de/about', ignore_query: true
    assert_equal '#faq-q5', page.evaluate_script('window.location.hash')
    assert_selector 'details#faq-q5[open]'

    visit '/#faq-q3'
    assert_current_path '/', ignore_query: true
    assert_selector 'details#faq-q3[open]'

    visit '/#unknown-legacy-fragment'
    assert_current_path '/', ignore_query: true
  end

  test 'mobile viewports (320px and 390px) handle homepage toggle, scenario tabs, guide TOC, blog, auth, and header passport switcher' do
    [320, 390].each do |width|
      page.driver.browser.execute_cdp('Emulation.setDeviceMetricsOverride', width: width, height: 844, deviceScaleFactor: 1, mobile: true)
      page.driver.browser.execute_cdp('Emulation.setTouchEmulationEnabled', enabled: true, maxTouchPoints: 1)

      # 1. Homepage: scenario tabs + direct 30 Apr / 1 May toggle + zero horizontal overflow
      visit '/'
      assert_selector '#landing-example-metric:not(.is-over)', text: '90 of 90 days'
      find('button.landing-exit-btn[data-exit-variant="over"]').click
      assert_selector '#landing-example-metric.is-over', text: '91 of 90 days'
      find('button.landing-scenario-btn[data-scenario="rolloff"]').click
      assert_selector '#landing-example-metric:not(.is-over)', text: '90 of 90 days'
      overflow = page.evaluate_script('document.documentElement.scrollWidth - document.documentElement.clientWidth')
      assert_operator overflow, :<=, 1, "Homepage overflowed by #{overflow}px at #{width}px"

      # 2. Guide (with mobile On this page TOC), Blog, and Auth pages: zero horizontal overflow
      ['/en/about', '/en/blog/extended-schengen-stay', '/en/users/sign_in', '/en/users/sign_up'].each do |path|
        visit path
        if path == '/en/about'
          find('details.guide-mobile-toc summary').click
          assert_selector 'details.guide-mobile-toc[open] a[href="#faq"]'
        end
        overflow = page.evaluate_script('document.documentElement.scrollWidth - document.documentElement.clientWidth')
        assert_operator overflow, :<=, 1, "#{path} overflowed by #{overflow}px at #{width}px"
      end
    end

    # 3. Mobile header passport picker updates traveler passport in place on Trips
    page.driver.browser.execute_cdp('Emulation.setDeviceMetricsOverride', width: 390, height: 844, deviceScaleFactor: 1, mobile: true)
    page.driver.browser.execute_cdp('Emulation.setTouchEmulationEnabled', enabled: true, maxTouchPoints: 1)
    user_login
    visit private_visits_path(locale: :en)
    find('button.navbar-toggler').click
    find('#personDropdown').click
    assert_selector '#header_passport_code_search'
    pick_passport 'India', from: 'header_passport_code'
    assert_current_path private_visits_path(locale: :en)
    # Switching to visa-required passport (India) immediately surfaces the Visas tab
    assert_selector 'a[data-planner-switch="visas"]'
    overflow = page.evaluate_script('document.documentElement.scrollWidth - document.documentElement.clientWidth')
    assert_operator overflow, :<=, 1, "Trips overflowed by #{overflow}px after mobile passport switch"

    # Compact mobile header + status card keep Trips cards compact and above the fold
    status_height = page.evaluate_script('document.querySelector(".calendar-status-card")?.getBoundingClientRect().height || 0')
    assert_operator status_height, :>, 0
    full_stay_height = page.evaluate_script('document.querySelector(".mobile-next-entry-full")?.getBoundingClientRect().height || 0')
    assert_operator status_height - full_stay_height, :<, 165, "Base mobile status card should remain compact (was #{(status_height - full_stay_height).round}px)"
    assert_operator full_stay_height, :<=, 28, "Full-stay row should fit on one line at 390px (was #{full_stay_height.round}px)"

    %w[.mobile-next-entry-primary .mobile-next-entry-full].each do |row|
      next unless page.has_selector?("#{row} .next-entry-help summary", wait: 0)

      find("#{row} .next-entry-help summary").click
      assert_selector "#{row} details[open] .next-entry-help-panel"
      find("#{row} .next-entry-help summary").click
      assert_no_selector "#{row} details[open]"
    end

    if page.has_selector?('.trip-row', wait: 1)
      assert_selector '.trip-list-actions .btn', count: 2
      heights = page.evaluate_script('Array.from(document.querySelectorAll(".trip-list-actions .btn"), button => button.getBoundingClientRect().height)')
      assert heights.all? { |height| height >= 44 }, "Trip buttons should have at least 44px tap targets (#{heights.inspect})"
      trip_rect = page.evaluate_script('document.querySelector(".trip-row").getBoundingClientRect()')
      assert_operator trip_rect['top'], :<, 650, "First trip row should be visible above the fold on 390x844 (top=#{trip_rect['top'].round}px)"
      assert_operator trip_rect['height'], :<, 150, "Mobile trip card should be compact (height=#{trip_rect['height'].round}px)"
    end

    # Collapsible mobile legend on Calendar includes the visa warning after switching to India
    visit private_days_path(locale: :en)
    assert_selector 'details.calendar-legend-mobile:not([open])'
    find('details.calendar-legend-mobile summary').click
    assert_selector 'details.calendar-legend-mobile[open] .calendar-legend-item', count: 5
    assert_selector '.calendar-legend-item.visa-warning', text: I18n.t('days.legend_visa')
    cal_overflow = page.evaluate_script('document.documentElement.scrollWidth - document.documentElement.clientWidth')
    assert_operator cal_overflow, :<=, 1, "Calendar overflowed by #{cal_overflow}px on 390px mobile"

    # Touch-and-hold + drag on mobile Calendar opens Add Visit modal with the dragged date range
    drag_result = page.evaluate_async_script(<<~JS)
      const done = arguments[arguments.length - 1];
      const month = document.querySelector('.calendar-month');
      const cells = month ? Array.from(month.querySelectorAll('.day-cell[data-date]')) : [];
      const startCell = cells[9];
      const endCell = cells[12];
      if (!startCell || !endCell) return done({ error: 'cells-missing' });
      startCell.scrollIntoView({ block: 'center', behavior: 'instant' });
      const makeTouch = (el, rect) => new Touch({
        identifier: 1,
        target: el,
        clientX: rect.left + rect.width / 2,
        clientY: rect.top + rect.height / 2,
        pageX: rect.left + rect.width / 2,
        pageY: rect.top + rect.height / 2
      });
      startCell.dispatchEvent(new TouchEvent('touchstart', {
        bubbles: true, cancelable: true,
        touches: [makeTouch(startCell, startCell.getBoundingClientRect())]
      }));
      setTimeout(() => {
        const selectingAfterHold = startCell.classList.contains('selecting');
        endCell.scrollIntoView({ block: 'center', behavior: 'instant' });
        document.dispatchEvent(new TouchEvent('touchmove', {
          bubbles: true, cancelable: true,
          touches: [makeTouch(endCell, endCell.getBoundingClientRect())]
        }));
        const selectedCount = document.querySelectorAll('.day-cell.selecting').length;
        document.dispatchEvent(new TouchEvent('touchend', {
          bubbles: true, cancelable: true, touches: []
        }));
        done({ selectingAfterHold, selectedCount, startDate: startCell.dataset.date, endDate: endCell.dataset.date });
      }, 420);
    JS
    assert drag_result['selectingAfterHold'], 'Long-press should activate selection on starting day cell'
    assert_equal 4, drag_result['selectedCount'], 'Dragging across 4 days should highlight 4 cells'
    assert_selector '#visitModal.show'
    assert_selector '#visit_entry_date'
    assert_equal drag_result['startDate'], find('#visit_entry_date').value
    assert_equal drag_result['endDate'], find('#visit_exit_date').value
    find('#visitModal button.btn-close').click
    assert_no_selector '#visitModal.show'

    # 4. Freedom of movement passport (Germany) shows exempt note in Current Status and hides 90/180 limit badges on Trips
    visit private_visits_path(locale: :en)
    find('button.navbar-toggler').click
    find('#personDropdown').click
    pick_passport 'Germany', from: 'header_passport_code'
    assert_selector '.calendar-status-card', text: 'The Schengen 90/180-day limit does not apply to your passport.'
    within '.calendar-status-card' do
      assert_no_text '/ 90'
    end
    assert_no_selector '.trip-status'
    assert_no_text 'Within limit'
    assert_no_text 'of 90'
  ensure
    page.driver.browser.execute_cdp('Emulation.clearDeviceMetricsOverride')
    page.driver.browser.execute_cdp('Emulation.setTouchEmulationEnabled', enabled: false)
    page.current_window.resize_to(1400, 1000)
  end
end
