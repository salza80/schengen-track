class UsersController < ApplicationController
  before_action :require_registered_account_for_deletion!, only: :destroy
  before_action :require_calculator_account!
  before_action :require_html_or_json!, only: [:update, :destroy]
  before_action :set_user

  def edit
  end

  def update
    respond_to do |format|
      if save_account_details
        format.html { redirect_to calculator_visits_path, notice: 'Your details were successfully updated.' }
        format.json { render json: { saved: true } }
      else
        format.html { render :edit, status: :unprocessable_entity }
        format.json { render json: @user.errors, status: :unprocessable_entity }
      end
    end
  end

  def destroy
    # Manually destroy all people (and their visits/visas via dependent: :delete_all) 
    # to avoid the prevent_last_person_deletion callback
    @user.people.each do |person|
      person.visits.delete_all
      person.visas.delete_all
    end
    @user.people.delete_all
    @user.destroy
    
    sign_out
    clear_session_hint unless guest_user || session[:calculator_nationality_code] || session[:calculator_nationality_id]
    redirect_to root_path, notice: 'Your account has been successfully deleted.'
  end

  private
    def require_registered_account_for_deletion!
      head :forbidden unless current_user && !current_user.is_guest?
    end

    # Use callbacks to share common setup or constraints between actions.
    def set_user
      @user = current_user_or_guest_user
    end

    def save_account_details
      @user.with_lock do
        attributes = user_params
        people = @user.people.lock
        primary = people.find_by(is_primary: true) || people.first
        if clearing_passport?(attributes, primary)
          @user.errors.add(:base, t('common.choose_nationality'))
          next false
        end

        category = attributes.delete(:passport_category)
        next false unless @user.update(attributes)

        if primary
          primary.passport_category = category if category
          primary.update!(@user.slice(:first_name, :last_name))
        else
          @user.initial_passport = category
          @user.ensure_primary_person
        end
        true
      end
    end

    # Never trust parameters from the scary internet, only allow the white list through.
    def user_params
      profile_attributes(:user)
    end
end
