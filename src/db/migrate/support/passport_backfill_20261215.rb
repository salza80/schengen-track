# Versioned SQL shared with the temporary dry-run task. No application models.
class PassportBackfill20261215
  def self.call(connection, ids, apply:, cutoff: 14.days.ago)
    mapping = ids.map { |code, id| "(#{connection.quote(code)}, #{Integer(id)})" }
    raise 'Missing passport crosswalk' if mapping.empty?

    # Only eligible accounts enter the work set. Keep the write and its counts in
    # the same snapshot. A concurrent selection must win over the migration.
    rows = connection.exec_query(<<~SQL, 'Passport backfill')
      WITH mapping(code, category_id) AS (VALUES #{mapping.join(', ')}),
      candidates AS (
        SELECT p.id, p.user_id, p.nationality_id, p.is_primary, m.category_id,
               COALESCE(c.country_code, CASE WHEN p.nationality_id IS NULL THEN 'missing' ELSE 'unknown' END) AS code,
               CASE
                 WHEN p.passport_category_id IS NOT NULL THEN 'selected'
                 WHEN p.is_primary AND u.nationality_id <> p.nationality_id THEN 'conflict'
                 WHEN m.category_id IS NULL THEN 'unmatched'
                 ELSE 'matched'
               END AS status
        FROM users u
        JOIN people p ON p.user_id = u.id
        LEFT JOIN countries c ON c.id = p.nationality_id
        LEFT JOIN mapping m ON m.code = upper(c.country_code)
        WHERE NOT u.guest OR u.updated_at >= #{connection.quote(cutoff.utc)}
      ),
      applied AS (
        #{apply ? UPDATE_MATCHES : "SELECT id FROM candidates WHERE status = 'matched'"}
      )
      SELECT c.code,
             CASE WHEN c.status = 'matched' AND a.id IS NULL THEN 'changed' ELSE c.status END AS outcome,
             count(*) AS total
      FROM candidates c LEFT JOIN applied a ON a.id = c.id
      GROUP BY 1, 2
    SQL

    totals = Hash.new { |hash, code| hash[code] = Hash.new(0) }
    rows.each { |row| totals[row['code']][row['outcome'].to_sym] = row['total'] }
    totals
  end

  UPDATE_MATCHES = <<~SQL.freeze
    UPDATE people p
    SET passport_category_id = c.category_id
    FROM candidates c
    WHERE c.status = 'matched' AND p.id = c.id
      AND p.passport_category_id IS NULL
      AND p.user_id = c.user_id AND p.nationality_id = c.nationality_id AND p.is_primary = c.is_primary
    RETURNING p.id
  SQL
  private_constant :UPDATE_MATCHES
end
