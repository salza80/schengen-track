class CalculatorPreferencesController < ApplicationController
  before_action :set_private_calculator_cache
  def update
    destination = %w[trips calendar].include?(params[:destination]) ? params[:destination] : 'trips'
    nationality_selected = false

    if anonymous_calculator?
      country_entry = PassportCatalog.find_by_code(params[:nationality_code])

      # Compatibility for forms cached before country codes were introduced.
      if params[:nationality_code].blank? && params[:nationality_id].present?
        legacy_country = Country.find_by(id: params[:nationality_id])
        country_entry = PassportCatalog.from_legacy(legacy_country&.country_code)
      end

      unless country_entry
        if request.format.json?
          return render json: { error: t('common.invalid_nationality') }, status: :unprocessable_entity
        end
        redirect_to destination_path(destination), alert: t('common.invalid_nationality'), allow_other_host: false
        return
      end

      session[:calculator_nationality_code] = country_entry.country_code
      session.delete(:calculator_nationality_id)
      remove_instance_variable(:@selected_calculator_nationality) if defined?(@selected_calculator_nationality)
      nationality_selected = true
    end

    set_session_hint if nationality_selected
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
