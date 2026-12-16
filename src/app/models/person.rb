class Person < ApplicationRecord
  include GuestCalculatorCapacity
  belongs_to :passport_category, optional: true
  belongs_to :user
  belongs_to :nationality, class_name: 'Country', foreign_key: :nationality_id, optional: true
  has_many :visits, dependent: :delete_all
  has_many :visas, dependent: :delete_all

  validates :first_name, presence: true
  validates :user_id, presence: true

  scope :ordered, -> { order(is_primary: :desc).order(Arel.sql("LOWER(COALESCE(first_name, '') || ' ' || COALESCE(last_name, ''))")) }

  before_destroy :prevent_primary_person_deletion
  before_destroy :prevent_last_person_deletion
  before_save :ensure_single_primary_for_user, if: :becoming_primary?

  def full_name
    [first_name, last_name].compact.join(' ')
  end

  # Before the one-time backfill, only an unambiguous original selection is usable.
  def passport
    return PassportCatalog.find_by_code(passport_category&.code) if passport_category_id
    return if legacy_passport_conflict?

    PassportCatalog.from_legacy(nationality&.country_code)
  end

  def legacy_passport_conflict?
    is_primary? && user&.nationality_id.present? && nationality_id.present? && user.nationality_id != nationality_id
  end

  def visa_required?
    passport&.visa_required? || false
  end

  # The application can start before the additive migration completes.
  def tracking_preference
    self[:visa_tracking_enabled] if has_attribute?(:visa_tracking_enabled)
  end

  def tracking_attributes
    has_attribute?(:visa_tracking_enabled) ? { visa_tracking_enabled: tracking_preference } : {}
  end

  def visa_tracking?
    return false unless passport&.tracking_available?

    tracking_preference.nil? ? visa_required? : tracking_preference
  end

  def freedom_of_movement?
    passport&.freedom_of_movement || false
  end

  private

  def becoming_primary?
    will_save_change_to_is_primary? && is_primary? && user.present?
  end

  def ensure_single_primary_for_user
    user.people.where.not(id: id).where(is_primary: true).update_all(is_primary: false)
  end

  def prevent_primary_person_deletion
    if is_primary
      errors.add(:base, "Cannot delete the primary person. Please make another person primary first.")
      throw(:abort)
    end
  end

  def prevent_last_person_deletion
    if user.people.count == 1
      errors.add(:base, "Cannot delete your only person")
      throw(:abort)
    end
  end
end
