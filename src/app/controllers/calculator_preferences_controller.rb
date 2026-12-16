class CalculatorPreferencesController < ApplicationController
  before_action :set_private_calculator_cache
  def update
    destination = %w[trips calendar].include?(params[:destination]) ? params[:destination] : 'trips'
    passport_selected = false

    if anonymous_calculator?
      passport = PassportCatalog.find_by_code(normalize_passport_form(params)[:passport_code])

      unless passport
        if request.format.json?
          return render json: { error: t('common.invalid_passport') }, status: :unprocessable_entity
        end
        redirect_to destination_path(destination), alert: t('common.invalid_passport'), allow_other_host: false
        return
      end

      clear_calculator_passport_session
      session[:calculator_passport_code] = passport.code
      passport_selected = true
    end

    set_session_hint if passport_selected
    respond_to do |format|
      format.html { redirect_to destination_path(destination), allow_other_host: false }
      format.json { render json: { selected: true } }
    end
  end

  private

  def destination_path(destination)
    continuation = params[:open] == 'trip' ? { open: 'trip' } : {}
    return calculator_visits_path({ locale: I18n.locale }.merge(continuation)) unless destination == 'calendar'

    date_params = params.permit(:year, :month, :day, :entry_date, :exit_date).to_h.compact_blank
    calculator_days_path({ locale: I18n.locale }.merge(date_params).merge(continuation))
  end
end
