class User < ApplicationRecord
  # Include default devise modules. Others available are:
  # :confirmable, :lockable, :timeoutable and :omniauthable
  belongs_to :nationality, class_name: 'Country', optional: true
  attr_accessor :initial_passport
  has_many :people, dependent: :delete_all
  validates :first_name, :last_name, presence: true

  devise :database_authenticatable, :registerable,
         :recoverable, :rememberable, :trackable, :validatable, 
         :omniauthable, :omniauth_providers => [:facebook]

  after_create :create_primary_person

  def full_name
    [first_name, last_name].join(' ').strip
  end

  def visa_required?
    people.find_by(is_primary: true)&.visa_required? || false
  end

  # Used when a guest registers a new account. The registered user's primary
  # person keeps the submitted profile details, while every guest person's
  # trips and visas are copied into the corresponding account person.
  def copy_from(user)
    return unless user && user.id != id

    guest_people = user.people.to_a
    guest_primary = guest_people.find(&:is_primary?) || guest_people.first
    return unless guest_primary

    my_primary = people.find_by(is_primary: true) || people.first
    return unless my_primary

    User.transaction do
      unless guest_primary.tracking_preference.nil?
        my_primary.update!(visa_tracking_enabled: guest_primary.tracking_preference)
      end
      copy_person_records(guest_primary, my_primary)

      guest_people.each do |guest_person|
        next if guest_person == guest_primary

        copied_person = people.create!(
          first_name: guest_person.first_name,
          last_name: guest_person.last_name,
          nationality_id: guest_person.nationality_id,
          **guest_person.tracking_attributes,
          passport_category_id: guest_person.passport_category_id,
          is_primary: false
        )
        copy_person_records(guest_person, copied_person)
      end
    end
  end

  def self.from_omniauth(auth, guest_user, fallback_passport = nil)
    unless auth.provider == 'facebook' && auth.uid.present?
      return new.tap { |user| user.errors.add(:base, :invalid) }
    end

    user = User.find_by(provider: auth.provider, uid: auth.uid)
    return user if user

    # Matching email addresses do not prove ownership of a local account. A
    # collision must fail validation rather than attaching this identity to it.
    guest_profile = guest_user&.people&.find_by(is_primary: true) || guest_user&.people&.first
    user = User.new do |user|
      user.provider = auth.provider
      user.uid = auth.uid
      user.email = auth.info.email
      user.password = Devise.friendly_token[0, 20]
      user.first_name = guest_profile&.first_name || auth.info.first_name || "New"
      user.last_name = guest_profile&.last_name || auth.info.last_name || "User"
      user.initial_passport = guest_profile ? PassportCategory.resolve(guest_profile.passport&.code) : fallback_passport
      user.nationality = Country.find_by(country_code: user.initial_passport.code) if user.initial_passport
    end
    return user unless user.save

    user.copy_from(guest_user)
    if data = auth.dig('extra', 'raw_info')
      user.first_name = data['first_name']
      user.last_name = data['last_name']
    end
    user.save
    user.reload
    Analytics::GoogleMeasurementProtocol.track(
      'user_signup',
      client_id: Analytics::GoogleMeasurementProtocol.client_id_from_key("user:#{user.id}"),
      params: {
        category: 'users',
        action: 'signup',
        label: 'facebook',
        signup_method: 'facebook',
        value: 1
      }
    )
    user
  end

  def self.new_with_session(params, session)
    super.tap do |user|
      
      if data = session['devise.facebook_data'] && session['devise.facebook_data']['extra']['raw_info']
        user.email = data['email'] if user.email.blank?
        user.first_name = data['first_name'] if user.first_name.blank?
        user.last_name = data['last_name'] if user.last_name.blank?
      end
    end
  end

  GUEST_ACTIVITY_INTERVAL = 24.hours

  def record_guest_activity
    return unless guest?

    now = Time.current
    cutoff = now - GUEST_ACTIVITY_INTERVAL
    return if updated_at > cutoff

    # Recheck in SQL so simultaneous requests with stale copies only write once.
    User.where(id: id, guest: true, updated_at: ..cutoff).update_all(updated_at: now)
  end

  def is_guest?
    self.guest
  end

  # Ensure user has at least one person record
  # Creates a primary person from user data if none exist
  def ensure_primary_person
    return if people.exists?
    
    Rails.logger.warn("User #{id} has no people - creating primary person from user data")
    
    people.create!(
      first_name: first_name.presence || 'User',
      last_name: last_name,
      passport_category: initial_passport,
      is_primary: true
    )
  end

  private

  def copy_person_records(source_person, target_person)
    source_person.visits.each do |visit|
      copied_visit = visit.dup
      copied_visit.person = target_person
      copied_visit.save!
    end

    source_person.visas.each { |visa| visa.copy_to!(target_person) }
  end

  def create_primary_person
    people.create!(
      first_name: first_name,
      last_name: last_name,
      nationality_id: nationality_id,
      passport_category: initial_passport,
      is_primary: true
    )
  end
end
