require 'net/http'
require 'date'
require 'json'
require 'cgi'

# Operational report only. HTTP responses never establish legal accuracy.
class GuidanceAudit
  def initialize(today: Date.today, request: nil, retry_delay: 2)
    @today = today
    @retry_delay = retry_delay
    @request = request || method(:request_url)
  end

  def run(passports:, countries:, policy:, revision:)
    refs = [{ id: 'eu_visa_policy', url: policy }]
    passports.each do |passport|
      refs << { id: "passport/#{passport.source_id}", url: passport.source,
                reviewed_on: passport.reviewed_on, code: passport.code }
      passport.conditions.each do |note|
        refs << { id: "condition/#{note.fetch('id')}/#{note.fetch('source')}", url: note.fetch('url'),
                  reviewed_on: note.fetch('reviewed_on'), review_by: note['review_by'], code: passport.code }
      end
      passport.guidance.values.flatten.each do |link|
        refs << { id: "link/#{link.fetch('id')}", url: link.fetch('url'), code: passport.code,
                  reviewed_on: link.fetch('reviewed_on') }
      end
    end

    links = refs.group_by { |ref| ref.fetch(:url) }.sort.map do |url, group|
      sources = group.group_by { |ref| ref.except(:code, :url) }.map do |ref, rows|
        ref.merge(passports: rows.filter_map { |row| row[:code] }.uniq.sort, alerts: alerts(ref))
      end
      check(url).merge(url: url, sources: sources)
    end
    dates = countries.filter_map do |country|
      date = country.schengen_start_date
      next unless date && (@today - 35..@today + 35).cover?(date)

      { destination: country.country_code, date: date.iso8601, status: date > @today ? 'upcoming' : 'recent' }
    end
    failed = links.any? do |link|
      link[:status] == 'repeated_missing' || link[:sources].any? do |ref|
        (ref[:alerts] & %w[review_overdue deadline_reached]).any?
      end
    end
    { version: 1, checked_on: @today.iso8601, revision: revision, failed: failed, links: links, country_dates: dates }
  end

  def summary(report)
    counts = report[:links].map { |link| link[:status] }.tally
    lines = ["## Guidance audit · #{report[:checked_on]}", '', 'Availability does not verify content.', '',
             counts.map { |status, count| "#{status} (#{count})" }.join(', '), '',
             '| Result | URL and HTTP attempts | Sources, passports and review alerts |', '|---|---|---|']
    report[:links].each do |link|
      sources = link[:sources].map do |ref|
        [ref[:id], ref[:passports].join(', '), ref[:reviewed_on], ref[:review_by], *ref[:alerts]].compact.join(' ')
      end
      attempts = link[:attempts].map { |attempt| attempt.values.join(' ') }
      lines << "| #{link[:status]} | #{escape([link[:url], *attempts].join(' → '))} | #{escape(sources.join(' / '))} |"
    end
    report[:country_dates].each { |date| lines << "\n* #{date.values.join(' ')}" }
    lines.join("\n") + "\n"
  end

  private

  def escape(text)
    CGI.escapeHTML(text).gsub('|', '&#124;').gsub(/[\r\n]/, ' ')
  end

  def alerts(ref)
    alerts = []
    if ref[:reviewed_on]
      due = Date.iso8601(ref[:reviewed_on]) >> 12
      alerts << (due <= @today ? 'review_overdue' : 'review_soon') if due <= @today + 35
    end
    if ref[:review_by]
      date = Date.iso8601(ref[:review_by])
      alerts << (date <= @today ? 'deadline_reached' : 'deadline_soon') if date <= @today + 35
    end
    alerts
  end

  def check(url)
    uri = URI.parse(url)
    attempts = []
    status = 'redirect_limit'
    6.times do
      code, location = @request.call(uri)
      attempts << { code: code }
      if [404, 410].include?(code)
        sleep @retry_delay
        code, location = @request.call(uri)
        attempts << { code: code }
      end
      if (300..399).cover?(code) && location
        target = URI.join(uri, location)
        attempts.last[:target] = target.to_s
        status = 'redirect_review'
        break unless target.is_a?(URI::HTTPS) && target.host == uri.host && target.port == uri.port && !target.userinfo

        uri = target
        status = 'redirect_limit'
        next
      end
      status = case code
               when 200 then attempts.any? { |a| a[:target] } ? 'redirect_review' : 'reachable'
               when 401, 403, 451 then 'blocked'
               when 429 then 'rate_limited'
               when 404, 410 then 'repeated_missing'
               when 408, 500..599 then 'transient'
               else 'manual_review'
               end
      break
    end
    { status: status, attempts: attempts }
  rescue IOError, SystemCallError, SocketError, Timeout::Error, OpenSSL::SSL::SSLError, Net::ProtocolError, Net::HTTPBadResponse, URI::Error => e
    { status: 'transient', attempts: attempts + [{ error: e.class.name }] }
  end

  def request_url(uri)
    Net::HTTP.start(uri.host, uri.port, use_ssl: true, open_timeout: 6, read_timeout: 10, max_retries: 0) do |http|
      http.request_get(uri.request_uri, 'User-Agent' => 'SchengenTrack guidance link check') do |response|
        return [response.code.to_i, response['location']]
      end
    end
  end
end
