require 'test_helper'
require Rails.root.join('lib/guidance_audit')

class GuidanceAuditTest < ActiveSupport::TestCase
  URL = 'https://example.org/details'.freeze

  test 'still reachable sources retain independent review dates and expired conditions' do
    calls = []
    audit = GuidanceAudit.new(today: Date.new(2027, 3, 1), request: ->(uri) { calls << uri.to_s; [200] })
    passport = PassportCatalog.find_by_code('GE').with(reviewed_on: '2026-03-01')
    report = audit.run(passports: [passport, PassportCatalog.find_by_code('UA')], countries: [],
                       policy: passport.source, revision: 'abc')
    assert_equal 1, calls.count(passport.source)
    assert_equal calls.uniq, calls
    assert report[:failed]
    summary = audit.summary(report)
    %w[GE UA condition/georgia_official/georgia deadline_reached review_overdue reachable].each do |word|
      assert_includes summary, word
    end
  end

  test 'upcoming rules and recent country changes are informational' do
    audit = GuidanceAudit.new(today: Date.new(2027, 2, 1), request: ->(_) { [200] })
    dates = [-36, -10, 30, 36].map { |delta| Country.new(country_code: 'XY', schengen_start_date: Date.new(2027, 2, 1) + delta) }
    report = audit.run(passports: [PassportCatalog.find_by_code('GE')], countries: dates, policy: URL, revision: 'abc')
    assert_equal %w[recent upcoming], report[:country_dates].pluck(:status)
    assert_includes audit.summary(report), 'deadline_soon'
    refute report[:failed]
  end

  test 'report preserves redirects and separates retry failures from blocked or transient responses' do
    { [[404], [410]] => 'repeated_missing', [[404], [200]] => 'reachable',
      [[410], [500]] => 'transient', [[301, '/'], [200]] => 'redirect_review',
      [[302, 'https://other.example/']] => 'redirect_review',
      [[202]] => 'manual_review', [[429]] => 'rate_limited', [[403]] => 'blocked', [[503]] => 'transient' }.each do |sequence, expected|
      responses = sequence.dup
      audit = GuidanceAudit.new(request: ->(_) { responses.shift || flunk }, retry_delay: 0)
      report = audit.run(passports: [], countries: [], policy: URL, revision: 'abc')
      link = report[:links].sole
      assert_equal expected, link[:status]
      assert_equal sequence.map(&:first), link[:attempts].pluck(:code)
      assert_equal (expected == 'repeated_missing'), report[:failed]
      assert_includes audit.summary(report), 'https://example.org/' if sequence.first.last == '/'
    end
  end

  test 'monthly job is also manually runnable and retains failed reports with read-only permissions' do
    workflow = YAML.safe_load_file(Rails.root.join('../.github/workflows/guidance-audit.yml'))
    triggers = workflow.fetch('on') { workflow.fetch(true) }
    assert_equal '17 6 1 * *', triggers.fetch('schedule').sole.fetch('cron')
    assert triggers.key?('workflow_dispatch')
    assert_equal({ 'contents' => 'read' }, workflow['permissions'])
    steps = workflow.dig('jobs', 'audit', 'steps')
    assert_equal 'always()', steps.last['if']
    assert_equal 'src/tmp/guidance-audit.json', steps.last.dig('with', 'path')
  end
end
