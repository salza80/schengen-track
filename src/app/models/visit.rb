class Visit < ApplicationRecord
  include GuestCalculatorCapacity
  belongs_to :country
  belongs_to :person
  validates :country, :person, :entry_date, presence: true
  validate :validate_dates
  
  default_scope { order('entry_date ASC, exit_date ASC, id ASC') }

  def self.allowed_date_range
    (Date.today - 20.years)..(Date.today + 20.years)
  end

  # initialise a new visit

  def self.with_default(person, visits: person.visits)
    new do |v|
      # Anonymous pages use DraftPerson to avoid loading Person schema metadata.
      # The persisted association is attached by FirstSave after form submit.
      v.person = person if person.is_a?(Person)
      previous_exit = visits.last&.exit_date
      if previous_exit && previous_exit < allowed_date_range.end
        v.entry_date = previous_exit.next_day
        v.exit_date = [v.entry_date.next_day, allowed_date_range.end].min
      end
    end
  end

  # Visits calculated fields
  def no_days
    return nil unless exit_date
    (exit_date - entry_date).to_i + 1
  end

  # Membership has one inclusive start and no end. Only the part of the
  # visit on or after accession counts, even when arrival was earlier.
  def schengen_entry_date
    start = country&.schengen_start_date
    return unless start && entry_date && start <= (exit_date || entry_date)

    [entry_date, start].max
  end

  def schengen?
    !schengen_entry_date.nil?
  end

  def schengen_duration
    return unless exit_date
    first = schengen_entry_date
    first ? (exit_date - first).to_i + 1 : 0
  end

  # Outside stops still separate entries in the visa history.
  def visa_check_date
    schengen_entry_date || entry_date
  end

  # get all previous visits
  def previous_visits
    person.visits.where('entry_date <= ? and id <> ?', entry_date, id)
  end
  
  # get all previous visits in the schengen zone only
  def previous_schengen_visits
    previous_visits.select(&:schengen?)
  end

  # get previous visits in the last 180 days
  def previous_180_days_visits
    person.visits.find_by_date((entry_date - 180.days), exit_date).select { |v| v.id != self.id && v.schengen? && v.entry_date <= entry_date }
  end

  # Methods applicable when VISA is required

  #check if a visa is required before entry
  def visa_required?
    person.visa_required? && schengen?
  end

 
  # check if a visa exists for this visit
  def visa_exists?
    schengen_visa.nil? == false
  end

  # get number of entries allowed on current visa
  def visa_entries_allowed
    visa = schengen_visa
    return nil unless visa
    visa.no_entries
  end

  # get the schengen visa for this visit
  def schengen_visa
    return nil unless person.visa_required?
    person.visas.find_schengen_visa(visa_check_date, exit_date)
  end
  
  #get all previous visits on the current visa
  def previous_visits_on_current_visa
    return previous_visits unless person.visa_required?
    visa = schengen_visa
    return Visit.none unless visa

    history = Schengen::VisaHistory.new(person)
    previous_visits.includes(:country).where('exit_date >= ? OR exit_date IS NULL', visa.start_date).select do |visit|
      history.visa_for_date(visit.visa_check_date) == visa
    end
  end

 # number of days overstay if visa dates have been overstayed
  def visa_date_overstay_days
    return nil unless exit_date
    return 0 unless visa_required?
    visa = schengen_visa
    return schengen_duration unless visa
    exit_date <= visa.end_date ? 0 : exit_date - visa.end_date
  end
  # check if visa has been overstayed by number of entry limit
  def visa_entry_overstay?
    return false unless person.visa_required? && schengen?
    return true unless visa_exists?
    visa = schengen_visa
    visa.no_entries != 0 && visa_entry_count > visa.no_entries
  end

  # number of visits on current visa
  def visa_entry_count
    p = previous_visits_on_current_visa.to_a << self
    return nil unless p
    cnt = 0
    prev_visit = nil
    p.each do |v|
      if v.schengen?
        if prev_visit.nil? == false && prev_visit.schengen?
          cnt += 1 if v.schengen_entry_date - prev_visit.exit_date > 1
        else
          cnt += 1
        end
      end
      prev_visit = v
    end
    cnt
  end

 # Scopes

  def self.find_by_date(start_date, end_date)
    return none if start_date.nil? && end_date.nil?
    if start_date.nil?
      where('entry_date <= ?', end_date)
    elsif end_date.nil?
      where('(entry_date >= :start_date or exit_date >= :start_date) or exit_date is null', start_date: start_date)
    else
      return none if end_date < start_date
      r = where('(entry_date >= :start_date and entry_date <= :end_date)', start_date: start_date, end_date: end_date)
      r += where('(exit_date >= :start_date and exit_date <= :end_date)', start_date: start_date, end_date: end_date )
      r += where('(entry_date <= :start_date) and (exit_date >= :end_date OR exit_date is null)', start_date: start_date, end_date: end_date)
      r.uniq(&:id)
    end
  end

  def date_overlap?(visits: person&.visits)
    conflicting_visit(visits).present?
  end

  def validate_dates(visits: person&.visits)
    dates_must_be_within_reasonable_range
    return unless entry_date
    if !exit_date || entry_date > exit_date
      errors.add(:base, I18n.t('planner.invalid_dates'))
      return
    end

    conflict = conflicting_visit(visits)
    return unless conflict

    errors.add(:base, I18n.t('planner.conflict', country: conflict.country.name,
                             start: I18n.l(conflict.entry_date, format: :travel),
                             finish: conflict.exit_date ? I18n.l(conflict.exit_date, format: :travel) : '…'))
  end

  private

  
  # Custom Validation Methods

  def conflicting_visit(visits)
    return unless visits && entry_date

    visits.find_by_date(entry_date, exit_date).find do |trip|
      trip != self && trip.exit_date != entry_date && trip.entry_date != exit_date
    end
  end

  def dates_must_be_within_reasonable_range
    allowed_dates = self.class.allowed_date_range

    if entry_date.present? && !allowed_dates.cover?(entry_date)
      errors.add(:entry_date, 'must be within 20 years of today')
    end

    if exit_date.present? && !allowed_dates.cover?(exit_date)
      errors.add(:exit_date, 'must be within 20 years of today')
    end
  end
end
