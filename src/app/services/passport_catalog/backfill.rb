require Rails.root.join('db/migrate/support/passport_backfill_20261215')

class PassportCatalog
  class Backfill
    def self.call(apply: false)
      ids = PassportCategory.where(revision: PassportCatalog.revision).pluck(:code, :id).to_h
      entries = PassportCatalog.all(locale: :en)
      raise 'Import passport catalog first' unless entries.all? { |entry| ids.key?(entry.code) }

      mapping = entries.filter_map { |entry| [entry.legacy_code, ids.fetch(entry.code)] if entry.legacy_code }.to_h
      PassportBackfill20261215.call(PassportCategory.connection, mapping, apply: apply)
    end
  end
end
