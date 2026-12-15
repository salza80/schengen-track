require_relative 'support/passport_backfill_20261215'

class BackfillTravellerPassports < ActiveRecord::Migration[8.1]
  # Frozen migration input from db/data/passports.csv at the revision below.
  # Each of these legacy country codes maps to the identical passport code.
  # Keep direct upgrades reproducible after removal of the runtime crosswalk.
  REVISION = '8fb1fa44554c15fa6e580b595c00e6f0b5107241bc5a40f42880534390af7b60'.freeze
  LEGACY_CODES = {
    'visa_free' => %w[
      AD AE AG AR AU BB BN BR BS CA CL CO CR DM FM GB GD GT HN IL JP KI KN KR LC MC
      MH MU MX MY NI NZ PA PE PW PY SB SG SM SV TL TO TT TV US UY VA VC VE WS
    ],
    'visa_required' => %w[
      AF AM AO AZ BD BF BH BI BJ BO BT BW BY BZ CD CF CG CI CM CN CU CV DJ DO DZ EC
      EG ER ET FJ GA GH GM GN GQ GW GY HT ID IN IQ IR JM JO KE KG KH KM KP KW KZ LA
      LB LK LR LS LY MA MG ML MM MN MR MV MW MZ NA NE NG NP NR OM PG PH PK PS QA RU
      RW SA SD SL SN SO SR SS ST SY SZ TD TG TH TJ TM TN TR TZ UG UZ VN VU YE ZA ZM
      ZW
    ],
    'conditional' => %w[
      AL BA GE HK MD ME MK MO RS SC TW UA XK
    ],
    'not_applicable' => %w[
      AT BE BG CH CY CZ DE DK EE ES FI FR GR HR HU IE IS IT LI LT LU LV MT NL NO PL
      PT RO SE SI SK
    ]
  }.freeze

  def up
    totals = { matched: 0, selected: 0, conflict: 0, unmatched: 0, changed: 0 }
    if connection.select_value('SELECT 1 FROM people LIMIT 1')
      ids = ensure_references
      report = PassportBackfill20261215.call(connection, ids, apply: true)
      report.each_value do |counts|
        counts.each { |status, count| totals[status] += count }
      end
    end

    say "Passport backfill: #{totals.to_json}"
    ActiveSupport::Notifications.instrument('passport_backfill.migration', totals: totals)
  end

  def down
    # Backfilled selections cannot be distinguished from subsequent user choices.
    raise ActiveRecord::IrreversibleMigration
  end

  private

  def ensure_references
    # The scheduled reference import runs after migrations. An upgrade from
    # before the passport schema needs these IDs now. Never replace existing IDs.
    values = LEGACY_CODES.flat_map do |requirement, codes|
      codes.map do |code|
        "(#{connection.quote(code)}, #{requirement == 'not_applicable'}, #{connection.quote(requirement)}, '#{REVISION}')"
      end
    end
    connection.execute(<<~SQL)
      INSERT INTO passport_categories (code, freedom_of_movement, requirement, revision)
      VALUES #{values.join(', ')}
      ON CONFLICT (code) DO NOTHING
    SQL
    codes = LEGACY_CODES.values.flatten
    ids = connection.select_rows('SELECT code, id FROM passport_categories').to_h.slice(*codes)
    raise 'Incomplete passport references' unless ids.size == codes.size

    ids
  end
end
