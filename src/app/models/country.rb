class Country < ApplicationRecord
  # Provisional application of the EU–UK agreement in respect of Gibraltar.
  NON_MEMBER_SHORT_STAY_STARTS = { 'GI' => Date.new(2026, 7, 15).freeze }.freeze
  GIBRALTAR_GUIDANCE_URL = 'https://www.gibraltar.gov.gi/treaty/residents-and-travellers'.freeze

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

  # A destination can share the rolling allowance without joining Schengen.
  # Whether the traveller is subject to that allowance is a separate check.
  def short_stay_counting_start_date
    NON_MEMBER_SHORT_STAY_STARTS.fetch(country_code, schengen_start_date)
  end

  def counts_toward_90_180?(date)
    start = short_stay_counting_start_date
    !start.nil? && date >= start
  end

  def gibraltar_guidance_on?(date)
    country_code == 'GI' && !date.nil? && date >= NON_MEMBER_SHORT_STAY_STARTS.fetch('GI')
  end

  private

  def translated_value_for(key, locale)
    return I18n.t(key, locale: locale) if I18n.exists?(key, locale)
    nil
  rescue I18n::MissingTranslationData
    nil
  end
end
