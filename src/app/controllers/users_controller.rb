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
    clear_session_hint unless guest_user || session[:calculator_passport_code]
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
        people = @user.people.lock
        primary = people.find_by(is_primary: true) || people.first
        attributes = profile_attributes(:user, primary)
        if clearing_passport?(attributes, primary)
          @user.errors.add(:base, t('common.choose_passport'))
          next false
        end

        category = attributes.delete(:passport_category)
        tracking = attributes.delete(:visa_tracking_enabled)
        unless @user.update(attributes)
          @submitted_person = primary || @user.people.build
          @submitted_person.passport_category = category if category
          @submitted_person.visa_tracking_enabled = tracking unless tracking.nil?
          next false
        end

        if primary
          primary.passport_category = category if category
          primary.visa_tracking_enabled = tracking unless tracking.nil?
          primary.update!(@user.slice(:first_name, :last_name))
        else
          @user.initial_passport = category
          created = @user.ensure_primary_person
          created.update!(visa_tracking_enabled: tracking) unless tracking.nil?
        end
        true
      end
    end
end
