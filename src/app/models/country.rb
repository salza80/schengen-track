class Country < ApplicationRecord
  # Keep through the drop release so warm Lambda instances never cache retired columns.
  self.ignored_columns += %w[visa_required biometric_required affiliate_booking_html]
  has_many :visits
  belongs_to :continent
  validates :country_code, :name, :continent, presence: true
  validates_inclusion_of :EU_member_state, in: [true, false]

  def name
    return self[:name] if I18n.locale == :en
    localized_name
  end

  def localized_name(locale = I18n.locale)
    key = "#{country_code}_name"
    translated_value_for(key, locale) || translated_value_for(key, I18n.default_locale) || self[:name]
  end

  def schengen?(use_date = Time.now)
    return false if schengen_start_date.nil?
    schengen_start_date <= use_date
  end

  private

  def translated_value_for(key, locale)
    return I18n.t(key, locale: locale) if I18n.exists?(key, locale)
    nil
  rescue I18n::MissingTranslationData
    nil
  end
end
