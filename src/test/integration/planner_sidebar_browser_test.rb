require 'test_helper'

class PlannerSidebarBrowserTest < JavascriptIntegrationTest
  def setup
    super
    @person = people(:sally_person)
    @person.visits.delete_all
  end

  def teardown
    page.current_window.resize_to(1400, 1000)
    super
  end

  test 'long trips and calendar keep the sidebar below the header and scroll tall cards independently' do
    24.times do |i|
      date = 1.year.ago.to_date - (i * 3)
      @person.visits.create!(country: countries(:Germany), entry_date: date, exit_date: date)
    end
    user_login
    page.current_window.resize_to(1200, 450)
    assert_selector '.trip-row', count: 24
    assert_sticky_sidebar

    visit private_days_path(locale: :en)
    assert_selector '.calendar-year-nav.sticky-top'
    assert_sticky_sidebar
  end

  test 'calendar refresh preserves a scrolled sidebar' do
    user_login
    page.current_window.resize_to(1200, 450)
    visit private_days_path(locale: :en)
    assert_selector '.calendar-sidebar-col .calendar-sidebar'
    page.execute_script(<<~JS)
      document.querySelector('.calendar-sidebar-col > .calendar-sidebar').scrollTop = 100;
      window.CalendarRefresh.refresh(function() { document.body.dataset.refreshed = 'true'; });
    JS
    assert_selector 'body[data-refreshed=true]'
    assert_equal 100, page.evaluate_script("document.querySelector('.calendar-sidebar-col > .calendar-sidebar').scrollTop")
  end

  test 'visas and travellers use the same height limit on short desktop screens' do
    @person.update!(passport_category: PassportCategory.resolve('IN'))
    user_login
    page.current_window.resize_to(1200, 450)
    [private_visas_path(locale: :en), people_path(locale: :en)].each do |path|
      visit path
      sidebar = find('.calendar-sidebar-col > .calendar-sidebar')
      assert_equal 'sticky', sidebar.style('position')['position']
      assert_equal 'auto', sidebar.style('overflow-y')['overflow-y']
      assert_operator sidebar.native.rect.height, :<, page.evaluate_script('window.innerHeight')
    end
  end

  test 'the Guide and blog sidebars share the same sticky scrolling behaviour' do
    page.driver.browser.execute_cdp('Emulation.setDeviceMetricsOverride', width: 1200, height: 350, deviceScaleFactor: 1, mobile: false)
    ['/en/about', blog_path(locale: :en, slug: 'extended-schengen-stay')].each do |path|
      visit path
      assert_selector 'nav.page-sidebar'
      assert_sticky_sidebar
    end
  ensure
    page.driver.browser.execute_cdp('Emulation.clearDeviceMetricsOverride')
  end

  test 'a short trip list does not stretch a sidebar that fits the viewport' do
    @person.visits.create!(country: countries(:Germany), entry_date: Time.zone.today - 88, exit_date: Time.zone.today)
    user_login
    page.current_window.resize_to(1200, 1400)
    assert_selector '.calendar-sidebar-col .next-entry-item'
    top, height, column = sidebar_dimensions(0)
    assert_operator height, :<=, column + 1
    assert_operator top + height, :<=, page.evaluate_script('window.innerHeight')
    assert page.evaluate_script(<<~JS)
      (() => {
        const sidebar = document.querySelector('.calendar-sidebar-col > .calendar-sidebar, nav.page-sidebar');
        return sidebar.scrollHeight <= sidebar.clientHeight;
      })()
    JS
  end

  private

  def assert_sticky_sidebar
    top = sidebar_dimensions(400).first
    assert_in_delta top, sidebar_dimensions(550).first, 1
    assert_operator top, :>=, page.evaluate_script("document.querySelector('nav.navbar').getBoundingClientRect().bottom")
    scroll, moved, bottom, viewport = page.evaluate_script(<<~JS)
      (() => {
        const sidebar = document.querySelector('.calendar-sidebar-col > .calendar-sidebar, nav.page-sidebar');
        const pageY = window.scrollY;
        sidebar.scrollTop = sidebar.scrollHeight;
        return [sidebar.scrollTop, window.scrollY - pageY, sidebar.lastElementChild.getBoundingClientRect().bottom, window.innerHeight];
      })()
    JS
    assert_operator scroll, :>, 0, current_path
    assert_equal 0, moved, current_path
    assert_operator bottom, :<=, viewport, current_path
    assert page.evaluate_script(<<~JS), current_path
      (() => {
        window.scrollTo({top: document.body.scrollHeight, behavior: 'instant'});
        const sidebar = document.querySelector('.calendar-sidebar-col > .calendar-sidebar, nav.page-sidebar');
        return sidebar.getBoundingClientRect().bottom <= document.querySelector('footer.site-footer').getBoundingClientRect().top + 1;
      })()
    JS
  end

  def sidebar_dimensions(scroll)
    page.evaluate_script(<<~JS, scroll)
      ((y) => {
        window.scrollTo({top: y, behavior: 'instant'});
        const sidebar = document.querySelector('.calendar-sidebar-col > .calendar-sidebar, nav.page-sidebar');
        const rect = sidebar.getBoundingClientRect();
        return [rect.top, rect.height, sidebar.parentElement.getBoundingClientRect().height];
      })(arguments[0])
    JS
  end
end
