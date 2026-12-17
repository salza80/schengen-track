class Person < ApplicationRecord
  # Keep through the drop release so warm Lambda instances never cache retired columns.
  self.ignored_columns += %w[nationality_id]
  include GuestCalculatorCapacity
  belongs_to :passport_category, optional: true
  belongs_to :user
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

  def passport
    PassportCatalog.find_by_code(passport_category&.code)
  end

  def visa_required?
    passport&.visa_required? || false
  end

  def visa_tracking?
    return false unless passport&.tracking_available?

    visa_tracking_enabled.nil? ? visa_required? : visa_tracking_enabled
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
