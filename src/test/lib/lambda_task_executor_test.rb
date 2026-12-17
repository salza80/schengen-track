require 'test_helper'
require 'minitest/mock'
require 'timeout'
require Rails.root.join('lib/lambda/task_executor')
require Rails.root.join('db/migrate/20261215130000_backfill_traveller_passports')

class LambdaTaskExecutorTest < ActiveSupport::TestCase
  test 'rate-limit readiness exercises the shared counter and accepts a full window' do
    freeze_time do
      2.times do
        assert_equal({ success: true }, Lambda::TaskExecutor.execute('command' => 'verify_rate_limit_store'))
      end
      counter = ApiRateLimit.find_by!(scope: 'deployment:readiness')
      assert_equal 2, counter.count
      assert_equal 'shared', counter.identifier
    end
  end

  test 'rate-limit readiness fails when its store is unavailable' do
    raw = Object.new
    raw.define_singleton_method(:exec_params) { |*| raise PG::UndefinedTable, 'missing table' }
    ActiveRecord::Base.connection.stub(:raw_connection, raw) do
      assert_raises(RateLimiters::DatabaseFixedWindow::Unavailable) do
        Lambda::TaskExecutor.execute('command' => 'verify_rate_limit_store')
      end
    end
  end

  test 'run_rake invokes no-argument tasks without hanging' do
    task_name = "test:lambda_task_executor_no_args_#{SecureRandom.hex(8)}"
    invoked = false
    Rake::Task.define_task(task_name) { invoked = true }

    Timeout.timeout(1) do
      Lambda::TaskExecutor.send(:run_rake, task_name)
    end

    assert invoked
  end

  test 'the ops response includes only aggregate totals for the current migration run' do
    executor = Lambda::TaskExecutor
    migration = lambda do |name|
      assert_equal 'db:migrate', name
      BackfillTravellerPassports.new.up
    end
    executor.stub(:run_rake, migration) do
      message = executor.send(:migrate_with_reports).sole
      totals = JSON.parse(message.delete_prefix('Passport backfill: '))
      assert_equal %w[changed conflict matched selected unmatched], totals.keys.sort
      assert_equal Person.count, totals.values.sum
      assert_operator totals.fetch('matched'), :>, 0
    end
    executor.stub(:run_rake, nil) { assert_empty executor.send(:migrate_with_reports) }
  end

  test 'weekly cleanup uses the most recent saved activity across the whole guest account' do
    now = Time.current.change(usec: 0)
    accounts = {}
    travel_to(now - 31.days) do
      %i[account traveller trip visa added margin idle registered].each do |kind|
        user = User.create!(email: "cleanup-#{kind}@example.com", password: 'password',
                            first_name: 'Guest', last_name: 'Test', guest: kind != :registered)
        other = user.people.create!(first_name: 'Other')
        trip = other.visits.create!(country: countries(:Australia), entry_date: Date.tomorrow, exit_date: Date.tomorrow)
        visa = other.visas.create!(start_date: Date.today, end_date: Date.today + 60, visa_type: 'S', no_entries: 1)
        accounts[kind] = [user, other, trip, visa]
      end
    end
    travel_to(now) do
      accounts[:margin][0].update_columns(updated_at: 30.days.ago - 23.hours)
      accounts[:account][0].update!(first_name: 'Changed')
      accounts[:traveller][1].update!(first_name: 'Changed')
      accounts[:trip][2].update!(exit_date: Date.tomorrow)
      accounts[:visa][3].update!(no_entries: 2)
      accounts[:added][1].visits.create!(country: countries(:Australia), entry_date: Date.today, exit_date: Date.today)
      result = Lambda::TaskExecutor.execute('command' => 'guest_cleanup', 'params' => { 'max_batches' => 1 })
      assert_equal 1, result[:stats]['deleted']
      assert_equal 0, result[:stats]['remaining']
      accounts.each do |kind, records|
        records.each { |record| assert_equal kind != :idle, record.class.exists?(record.id), kind.to_s }
      end
    end
  end

  test 'guest cleanup keeps max_batches when limit_date is omitted' do
    old_guest = User.create!(
      email: 'old-guest@example.com',
      password: 'password',
      first_name: 'Old',
      last_name: 'Guest',
      nationality: countries(:Australia),
      guest: true
    )
    old_guest.people.update_all(updated_at: 45.days.ago)
    old_guest.update_columns(created_at: 45.days.ago, updated_at: 45.days.ago)

    result = Lambda::TaskExecutor.execute(
      'command' => 'guest_cleanup',
      'params' => { 'max_batches' => 5 }
    )

    assert_equal true, result[:success]
    assert_equal 1, result[:stats]['deleted']
    assert_equal 1, result[:stats]['batches']
    assert_equal 0, result[:stats]['remaining']
    assert_not User.exists?(old_guest.id)
  end

  test 'guest cleanup keeps completed batches when a later batch fails' do
    old_guests = 101.times.map do |index|
      user = User.create!(
        email: "old-guest-#{index}-#{SecureRandom.hex(4)}@example.com",
        password: 'password',
        first_name: 'Old',
        last_name: 'Guest',
        nationality: countries(:Australia),
        guest: true
      )
      user.people.update_all(updated_at: 45.days.ago)
      user.update_columns(created_at: 45.days.ago, updated_at: 45.days.ago)
      user
    end
    old_guest_ids = old_guests.map(&:id).sort
    failing_batch_user_id = old_guest_ids.fetch(100)

    original_where = Person.method(:where)
    Person.define_singleton_method(:where) do |conditions = nil, *args|
      if conditions.is_a?(Hash) && Array(conditions[:user_id]).include?(failing_batch_user_id)
        raise 'forced guest cleanup failure'
      end

      original_where.call(conditions, *args)
    end

    error = assert_raises(RuntimeError) do
      Lambda::TaskExecutor.execute(
        'command' => 'guest_cleanup',
        'params' => { 'max_batches' => 2 }
      )
    end
    assert_match 'forced guest cleanup failure', error.message

    assert_equal 100, old_guest_ids.count { |id| !User.exists?(id) }
    assert_equal 1, old_guest_ids.count { |id| User.exists?(id) }
  ensure
    Person.define_singleton_method(:where, original_where) if original_where
  end
end
