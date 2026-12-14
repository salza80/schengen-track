class VisasController < ApplicationController
  include CalculatorVisits
  include CalculatorSidebarSummary
  before_action :set_private_calculator_cache
  before_action :require_html_or_json!, only: [:create, :update, :destroy]
  include GuestCalculatorAbuseControl
  before_action :limit_guest_reads!, only: [:index]
  before_action :require_calculator_record_account!, only: [:edit, :update, :destroy]
  before_action :require_visa_creation, only: [:new, :create]
  before_action :set_visa, only: [:edit, :update, :destroy]

  # GET /my/visas
  def index
    unless visas_tab_available?
      return redirect_to calculator_visits_path(locale: I18n.locale)
    end

    calc = Schengen::Calculator.new(current_person, visits: calculator_visits)
    @visits = calc.visits
    @visas = current_person.visas.all
    @next_entry_days = calc.next_entry_days
    setup_sidebar_data(calc)
    @show_sidebar_legend = false
    @meta_title = "#{I18n.t('visas.page_title')} | #{I18n.t('common.schengen_calculator')}"
    @meta_description = I18n.t('visas.page_description')
  end

  # GET /visas/new
  def new
    respond_to do |format|
      format.json do
        @visa = Visa.new(params.permit(:start_date, :end_date))
        @visa.no_entries = 0
        render_visa_form(t('visits.add_visa'))
      end
    end
  end

  # GET /visas/1/edit
  def edit
    respond_to do |format|
      format.json { render_visa_form(t('visas.edit_title')) }
    end
  end

  # POST /visas
  # POST /visas.json
  def create
    if anonymous_calculator?
      result = AnonymousCalculator::FirstSave.call(
        nationality: calculator_nationality_record,
        record_class: Visa,
        attributes: visa_params
      )
      @visa = result.record
      establish_guest_session(result.user, result.person) if result.success?
    else
      @visa = current_person.visas.build(visa_params)
      @visa.visa_type = 'S'
      @visa.save
    end

    if @visa.persisted?
      Analytics::GoogleMeasurementProtocol.track(
        'user_add_visa',
        request: request,
        params: {
          category: 'visas',
          action: 'add_visa',
          value: 1
        }
      )
    end

    respond_to do |format|
      if @visa.persisted?
        format.html { redirect_to calculator_visas_path(locale: I18n.locale), notice: 'Visa was successfully created.' }
        format.json { render json: { saved: true }, status: :created }
      else
        format.html { render plain: @visa.errors.full_messages.to_sentence, status: :unprocessable_entity }
        format.json do
          if request.xhr?
            render_visa_form(t('visits.add_visa'), status: :unprocessable_entity)
          else
            render json: @visa.errors, status: :unprocessable_entity
          end
        end
      end
    end
  end

  # PATCH/PUT /visas/1
  # PATCH/PUT /visas/1.json
  def update
    respond_to do |format|
      if @visa.update(visa_params)
        format.html { redirect_to calculator_visas_path(locale: I18n.locale), notice: 'Visa was successfully updated.' }
        format.json { render json: { saved: true } }
      else
        format.html { render plain: @visa.errors.full_messages.to_sentence, status: :unprocessable_entity }
        format.json do
          if request.xhr?
            render_visa_form(t('visas.edit_title'), status: :unprocessable_entity)
          else
            render json: @visa.errors, status: :unprocessable_entity
          end
        end
      end
    end
  end

  # DELETE /visas/1
  # DELETE /visas/1.json
  def destroy
    @visa.destroy
    respond_to do |format|
      format.html { redirect_to calculator_visas_path(locale: I18n.locale), notice: 'Visa was successfully destroyed.' }
      format.json { head :no_content }
    end
  end

  private
    def require_visa_creation
      return render_calculator_nationality_required if anonymous_calculator? && !calculator_nationality_selected?

      head :forbidden unless visa_creation_available?
    end

    def render_visa_form(title, status: :ok)
      render json: {
        html: render_to_string(partial: 'visas/form', formats: [:html]),
        title: title, save_label: t('common.save')
      }, status: status
    end

    # Use callbacks to share common setup or constraints between actions.
    def set_visa
      @visa = current_person.visas.find(params[:id])
    end

    # Never trust parameters from the scary internet, only allow the white list through.
    def visa_params
      params.require(:visa).permit(:start_date, :end_date, :no_entries)
    end
end
