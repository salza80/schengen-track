# frozen_string_literal: true

module AnonymousCalculator
  class FirstSave
    Result = Struct.new(:record, :user, :person, keyword_init: true) do
      def success?
        record.persisted?
      end
    end

    def self.call(passport:, record_class:, attributes:)
      new(passport:, record_class:, attributes:).call
    end

    def initialize(passport:, record_class:, attributes:)
      raise ArgumentError, 'unsupported calculator record' unless [Visit, Visa].include?(record_class)
      raise ArgumentError, 'passport is required' unless passport&.persisted?

      @passport = passport
      @record_class = record_class
      @attributes = attributes
    end

    def call
      user = person = record = nil

      User.transaction do
        user = User.create!(
          guest: true,
          email: "guest_#{SecureRandom.uuid}@example.com",
          password: Devise.friendly_token.first(20),
          first_name: 'Guest',
          last_name: 'User',
          initial_passport: @passport
        )
        person = user.people.find_by!(is_primary: true)
        record = person.public_send(association_name).build(@attributes)
        record.visa_type = 'S' if record.is_a?(Visa)
        raise ActiveRecord::Rollback unless record.save
      end

      Result.new(record:, user: record&.persisted? ? user : nil, person: record&.persisted? ? person : nil)
    end

    private

    def association_name
      @record_class == Visit ? :visits : :visas
    end
  end
end
