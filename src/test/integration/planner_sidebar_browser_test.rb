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

  test 'long trips and calendar keep the sidebar below the header without a nested scrollbar' do
    24.times do |i|
      date = 1.year.ago.to_date - (i * 3)
      @person.visits.create!(country: countries(:Germany), entry_date: date, exit_date: date)
    end
    user_login
    page.current_window.resize_to(1200, 650)
    assert_selector '.trip-row', count: 24
    assert_sticky_sidebar

    visit private_days_path(locale: :en)
    assert_selector '.calendar-year-nav.sticky-top'
    assert_sticky_sidebar
  end

  test 'a sidebar taller than the trips follows the page instead of sticking' do
    @person.visits.create!(country: countries(:Germany), entry_date: Time.zone.today - 88, exit_date: Time.zone.today)
    user_login
    page.current_window.resize_to(1200, 650)
    assert_selector '.calendar-sidebar-col .next-entry-item'
    top, height, column = sidebar_dimensions(0)
    assert_in_delta height, column, 1
    assert_in_delta top - 120, sidebar_dimensions(120).first, 1
  end

  private

  def assert_sticky_sidebar
    top = sidebar_dimensions(120).first
    assert_in_delta top, sidebar_dimensions(240).first, 1
    assert_operator top, :>=, page.evaluate_script("document.querySelector('nav.navbar').getBoundingClientRect().bottom")
    assert_equal 'visible', find('.calendar-sidebar-col .calendar-sidebar').style('overflow-y')['overflow-y']
    assert page.evaluate_script(<<~JS)
      (() => {
        window.scrollTo({top: document.body.scrollHeight, behavior: 'instant'});
        const sidebar = document.querySelector('.calendar-sidebar-col .calendar-sidebar');
        return sidebar.getBoundingClientRect().bottom <= document.querySelector('footer').getBoundingClientRect().top + 1;
      })()
    JS
  end

  def sidebar_dimensions(scroll)
    page.evaluate_script(<<~JS, scroll)
      ((y) => {
        window.scrollTo({top: y, behavior: 'instant'});
        const sidebar = document.querySelector('.calendar-sidebar-col .calendar-sidebar');
        const rect = sidebar.getBoundingClientRect();
        return [rect.top, rect.height, sidebar.parentElement.getBoundingClientRect().height];
      })(arguments[0])
    JS
  end
end
