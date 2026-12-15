class PassportCatalog
  # The deployment imports reference data only. This separate task defaults to a dry run.
  class Backfill
    def self.call(apply: false)
      ids = PassportCategory.where(revision: PassportCatalog.revision).pluck(:code, :id).to_h
      missing = PassportCatalog.all.map(&:code) - ids.keys
      raise "Import passport catalog first: #{missing.join(', ')}" if missing.any?

      totals = Hash.new { |hash, code| hash[code] = Hash.new(0) }
      Person.includes(:nationality, :user).find_each do |person|
        code = person.nationality&.country_code || (person.nationality_id ? 'unknown' : 'missing')
        totals[code][classify(person, code, ids, apply)] += 1
      end
      totals
    end

    def self.classify(person, code, ids, apply)
      return :selected if person.passport_category_id
      return :conflict if person.legacy_passport_conflict?

      entry = PassportCatalog.from_legacy(code)
      return :unmatched unless entry
      return :matched unless apply

      person.with_lock do
        # Recheck both the legacy identity and any selection made during the scan.
        return :changed if person.passport_category_id || person.passport != entry

        person.update_columns(passport_category_id: ids.fetch(entry.code))
        :matched
      end
    end
    private_class_method :classify
  end
end
