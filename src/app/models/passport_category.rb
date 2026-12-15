# Stable references only. The bundled catalog owns presentation and code validity.
class PassportCategory < ApplicationRecord
  def self.import!
    entries = PassportCatalog.all(locale: :en)
    rows = entries.map do |entry|
      { code: entry.code, freedom_of_movement: entry.freedom_of_movement,
        requirement: entry.requirement, revision: PassportCatalog.revision }
    end
    upsert_all(rows, unique_by: :code)
  end

  def self.resolve(code)
    return if code.blank?

    entry = PassportCatalog.find_by_code(code)
    find_by!(code: entry.code) if entry
  end
end
