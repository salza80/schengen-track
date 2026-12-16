class PeopleController < ApplicationController
  include GuestCalculatorAbuseControl
  include CalculatorVisits
  include CalculatorSidebarSummary
  before_action :require_calculator_account!, only: [:index, :new, :create]
  before_action :require_calculator_record_account!, only: [:edit, :update, :destroy, :set_current, :make_primary, :update_passport]
  before_action :set_person, only: [:edit, :update, :destroy, :set_current, :make_primary, :update_passport]

  def index
    @people = current_user_or_guest_user.people.includes(:passport_category, :nationality).ordered
    return unless current_person.passport

    calc = Schengen::Calculator.new(current_person, visits: calculator_visits)
    @visits = calc.visits
    setup_sidebar_data(calc)
  end

  def new
    @person = current_user_or_guest_user.people.new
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
    attributes = person_params
    if clearing_passport?(attributes, @person)
      @person.errors.add(:base, t('common.choose_passport'))
      return render :edit, status: :unprocessable_entity
    end

    if @person.update(attributes.compact)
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
    unless @person.passport
      # Keep the calendar date or visa view when switching from a guarded page.
      # Other origins (including Manage Travellers) must lead straight to the picker.
      origin = request.referer.to_s.partition('?').first
      if [private_days_url, private_visas_url].include?(origin)
        return redirect_back_or_to private_visits_path, allow_other_host: false
      end

      return redirect_to private_visits_path
    end

    redirect_back_or_to root_path, notice: "Switched to #{@person.full_name}"
  end

  def make_primary
    # Changing primary must not turn a conflicting legacy value into a selection,
    # or compare the new primary to the previous account holder's passport.
    current_user_or_guest_user.with_lock do
      previous = current_user_or_guest_user.people.lock.find_by(is_primary: true)
      if previous && !previous.passport_category_id && previous.legacy_passport_conflict?
        return redirect_to edit_person_path(previous), alert: t('passports.picker')
      end

      @person.lock!
      category = PassportCategory.resolve(@person.passport&.code)
      @person.update!(is_primary: true, passport_category: category || @person.passport_category)
    end

    redirect_back_or_to people_path, notice: "#{@person.full_name} is now your primary person"
  end

  def update_passport
    category = PassportCategory.resolve(normalize_passport_form(params)[:passport_code])
    if category && @person.update(passport_category: category)
      notice = t('common.passport_summary', passport: @person.passport.name)
      case params[:destination]
      when 'days'
        redirect_to private_days_path(params.permit(:year, :month, :day).to_h.symbolize_keys.merge(locale: I18n.locale)), notice: notice
      when 'visas'
        redirect_to calculator_visas_path(locale: I18n.locale), notice: notice
      when 'visits'
        redirect_to calculator_visits_path(locale: I18n.locale), notice: notice
      else
        redirect_back_or_to calculator_visits_path(locale: I18n.locale), notice: notice, allow_other_host: false
      end
    else
      redirect_back_or_to calculator_visits_path(locale: I18n.locale),
                          alert: t('common.invalid_passport')
    end
  end

  private

  def set_person
    @person = current_user_or_guest_user.people.find(params[:id])
  end

  def person_params
    profile_attributes(:person, @person)
  end
end
