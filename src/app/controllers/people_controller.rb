class PeopleController < ApplicationController
  include GuestCalculatorAbuseControl
  include CalculatorVisits
  include CalculatorSidebarSummary
  before_action :require_calculator_account!, only: [:index, :new, :create]
  before_action :require_calculator_record_account!, only: [:edit, :update, :destroy, :set_current, :make_primary, :update_nationality]
  before_action :set_person, only: [:edit, :update, :destroy, :set_current, :make_primary, :update_nationality]

  def index
    @people = current_user_or_guest_user.people.ordered
    calc = Schengen::Calculator.new(current_person, visits: calculator_visits)
    @visits = calc.visits
    setup_sidebar_data(calc)
  end

  def new
    @person = current_user_or_guest_user.people.new
    # Pre-fill nationality from primary person
    primary_person = current_user_or_guest_user.people.find_by(is_primary: true)
    @person.nationality_id = primary_person&.nationality_id
  end

  def create
    @person = current_user_or_guest_user.people.new(person_params)
    
    if @person.save
      # Track analytics when users create additional people (not primary)
      if current_user_or_guest_user.people.count > 1
        Analytics::GoogleMeasurementProtocol.track(
          'people_create_additional_person',
          request: request,
          params: {
            category: 'people',
            action: 'create_additional_person',
            label: 'multi_person_tracking',
            value: 1
          }
        )
      end
      
      redirect_to people_path, notice: 'Person was successfully created.'
    else
      render :new, status: :unprocessable_entity
    end
  end

  def edit
  end

  def update
    if @person.update(person_params)
      redirect_to people_path, notice: 'Person was successfully updated.'
    else
      render :edit, status: :unprocessable_entity
    end
  end

  def destroy
    if @person.is_primary
      redirect_to people_path, alert: 'Cannot delete the primary person. Please make another person primary first.'
    elsif @person.destroy
      redirect_to people_path, notice: 'Person was successfully deleted.'
    else
      redirect_to people_path, alert: @person.errors.full_messages.join(', ')
    end
  end

  def set_current
    session[:current_person_id] = @person.id
    redirect_back_or_to root_path, notice: "Switched to #{@person.full_name}"
  end

  def make_primary
    # Remove primary status from all user's people
    current_user_or_guest_user.people.update_all(is_primary: false)
    
    # Make this person primary
    @person.update(is_primary: true)

    redirect_back_or_to people_path, notice: "#{@person.full_name} is now your primary person"
  end

  def update_nationality
    country = Country.find_by(country_code: params[:nationality_code].to_s.upcase)
    if country && @person.update(nationality: country)
      redirect_back_or_to calculator_visits_path(locale: I18n.locale),
                          notice: t('common.nationality_summary', nationality: country.localized_name)
    else
      redirect_back_or_to calculator_visits_path(locale: I18n.locale),
                          alert: t('common.invalid_nationality')
    end
  end

  private

  def set_person
    @person = current_user_or_guest_user.people.find(params[:id])
  end

  def person_params
    profile_attributes(:person)
  end
end
