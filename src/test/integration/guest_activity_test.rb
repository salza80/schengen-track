require 'test_helper'

class GuestActivityTest < ActionDispatch::IntegrationTest
  setup do
    source = User.create!(guest: true, email: "activity-#{SecureRandom.hex}@example.com",
                          password: 'password', first_name: 'Guest', last_name: 'Test')
    source.people.first.update!(passport_category: PassportCategory.resolve('CN'))
    @guest = import_guest_calculation(source)
    @person = @guest.people.first
  end

  test 'private planner pages share a single activity write per 24 hours' do
    start = Time.current.change(usec: 0)
    @guest.update_columns(updated_at: start - 24.hours)
    paths = [private_visits_path, private_days_path, private_visas_path, people_path]
    paths.each_with_index do |path, i|
      travel_to(start + i * 24.hours) do
        assert_equal 1, account_updates { get path }
        assert_response :success
        assert_equal Time.current, @guest.reload.updated_at
      end
      travel_to(start + (i + 1) * 24.hours - 1.second) do
        paths.each do |other|
          assert_equal 0, account_updates { get other }
          assert_response :success
        end
      end
    end
  end

  test 'public pages, header hydration, prefetch, HEAD and calendar JSON do not extend retention' do
    @guest.update_columns(updated_at: 40.days.ago)
    assert_equal 0, account_updates {
      get visits_path
      get days_path
      get session_header_path
      get private_visits_path, headers: { 'Sec-Purpose' => 'prefetch' }
      head private_days_path
      get private_days_path(format: :json)
    }
  end

  test 'saves and deletes share the same daily budget as views' do
    @guest.update_columns(updated_at: 40.days.ago)
    assert_equal 1, account_updates {
      post visas_path(format: :json), params: { visa: { start_date: Date.today, end_date: Date.tomorrow, no_entries: 1 } }
    }
    assert_response :created
    visa = @person.visas.first!
    assert_equal 0, account_updates { patch visa_path(visa, format: :json), params: { visa: { no_entries: 2 } } }
    assert_response :success
    @guest.update_columns(updated_at: 25.hours.ago)
    assert_equal 1, account_updates { delete visa_path(visa, format: :json) }
    assert_response :no_content
    assert_equal 0, account_updates { get people_path }
  end

  test 'a stale copy cannot overwrite a concurrent refresh or touch a registered account' do
    @guest.update_columns(updated_at: 40.days.ago)
    stale = User.find(@guest.id)
    assert_equal 1, @guest.record_guest_activity
    assert_equal 0, stale.record_guest_activity
    account = users(:Sally)
    account.update_columns(updated_at: 40.days.ago)
    assert_equal 0, account_updates { account.record_guest_activity }
  end

  private

  def account_updates(&block)
    capture_database_queries(&block).count { |sql| sql.match?(/UPDATE "users"/i) }
  end
end
