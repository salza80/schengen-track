class Visit < ApplicationRecord
  include GuestCalculatorCapacity
  belongs_to :country
  belongs_to :person
  validates :country, :person, :entry_date, presence: true
  validate :validate_dates
  
  default_scope { order('entry_date ASC, exit_date ASC, id ASC') }

  # Match the persisted order for ties. An edit keeps its ID and a new
  # record will receive an ID after all existing stops with identical dates.
  def self.with_preview(history, preview, replacing_id)
    draft_id = replacing_id.present? ? replacing_id.to_i : Float::INFINITY
    (history + [preview]).sort_by { |visit| [visit.entry_date, visit.exit_date, visit.id || draft_id] }
  end

  def self.allowed_date_range(as_of = Date.today)
    (as_of - 20.years)..(as_of + 20.years)
  end

  def copy_to!(traveller)
    copy = dup
    copy.person = traveller
    if persisted? && entry_date && entry_date < self.class.allowed_date_range.begin &&
       !will_save_change_to_entry_date? && !will_save_change_to_exit_date?
      # Preserve the original cutoff across a claim followed by registration.
      copy.created_at = created_at_in_database
      copy.save!(context: :copy_saved_visit)
    else
      copy.save!
    end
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

  # The rolling allowance and physical membership can start on different dates.
  def schengen_entry_date(traveller: nil)
    traveller ||= person if country&.country_code == 'GI'
    entry_from(Schengen::ShortStayRule.start_date(country, traveller: traveller))
  end

  def schengen_membership_entry_date
    entry_from(country&.schengen_start_date)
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
    schengen_membership_entry_date || entry_date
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
    person.visa_required? && schengen_membership_entry_date.present?
  end

 
  # check if a visa exists for this visit
  def visa_exists?
    schengen_visa.nil? == false
  end

  # get number of entries allowed on current visa
  def visa_entries_allowed
    schengen_visa&.entry_limit
  end

  # get the schengen visa for this visit
  def schengen_visa
    return nil unless person.visa_tracking?
    person.visas.find_schengen_visa(visa_check_date, exit_date)
  end
  
  def visa_date_overstay_days
    Schengen::VisaHistory.new(person).uncovered_days(self) if person.visa_tracking?
  end

  def visa_entry_overstay?
    return false unless schengen_membership_entry_date

    limit = visa_entries_allowed
    limit.to_i.positive? && visa_entry_count > limit
  end

  def visa_entry_count
    return 0 unless schengen_membership_entry_date && person.visa_tracking?

    draft = new_record? || has_changes_to_save?
    history = Schengen::VisaHistory.new(person, preview: (self if draft), replacing_id: (id if draft))
    history.entry_count_for(self)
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

  
  def entry_from(start)
    return unless start && entry_date && start <= (exit_date || entry_date)

    [entry_date, start].max
  end

  # Custom Validation Methods

  def conflicting_visit(visits)
    return unless visits && entry_date

    visits.find_by_date(entry_date, exit_date).find do |trip|
      trip != self && trip.exit_date != entry_date && trip.entry_date != exit_date
    end
  end

  def dates_must_be_within_reasonable_range
    allowed_dates = self.class.allowed_date_range
    if validation_context == :copy_saved_visit && created_at
      allowed_dates = self.class.allowed_date_range(created_at.to_date).begin..allowed_dates.end
    end

    if entry_date.present? && !allowed_dates.cover?(entry_date)
      errors.add(:entry_date, 'must be within 20 years of today')
    end

    if exit_date.present? && !allowed_dates.cover?(exit_date)
      errors.add(:exit_date, 'must be within 20 years of today')
    end
  end
end
