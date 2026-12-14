require 'test_helper'

class UsersControllerTest < ActionController::TestCase
  include Devise::Test::ControllerHelpers
  setup do
    @user = users(:Sally)
  end

  test 'account edits resolve submitted country codes for the primary traveler' do
    login
    get :edit
    assert_select 'select[name="user[nationality_code]"] option[value="IN"]'
    patch :update, params: { user: { nationality_code: 'IN' } }
    assert_equal countries(:India), @user.reload.nationality
    assert_equal countries(:India), @user.people.find_by!(is_primary: true).nationality
  end

  test "should get edit" do
    login
    get :edit
    assert_response :success
  end

  test "should update person" do
    login
    primary_person = @user.people.find_by(is_primary: true)
    patch :update, params: { user: { first_name: 'Updated', last_name: 'Name', nationality_id: @user.nationality_id }}
    assert_redirected_to private_visits_path
    
    # Check both user and primary person are updated
    @user.reload
    primary_person.reload
    assert_equal 'Updated', @user.first_name
    assert_equal 'Name', @user.last_name
    assert_equal 'Updated', primary_person.first_name
    assert_equal 'Name', primary_person.last_name
  end

  test 'JSON account update acknowledges the saved details' do
    login
    patch :update, params: { user: { first_name: 'Updated' } }, format: :json

    assert_response :ok
    assert_equal({ 'saved' => true }, response.parsed_body)
    assert_equal 'Updated', @user.reload.first_name
    assert_equal 'Updated', @user.people.find_by!(is_primary: true).first_name
  end

  test 'account update restores a missing primary traveler with the saved details' do
    user = User.create!(email: 'legacy-details@example.test', password: 'password',
                        first_name: 'Old', last_name: 'Name', nationality: @user.nationality)
    user.people.delete_all
    sign_in user

    patch :update, params: { user: { first_name: 'Updated' } }, format: :json

    assert_response :ok
    assert_equal({ 'saved' => true }, response.parsed_body)
    assert_equal 'Updated', user.reload.first_name
    assert_equal 'Updated', user.people.find_by!(is_primary: true).first_name
  end

  test "should destroy user account" do
    login
    people_count = @user.people.count
    assert_difference('User.count', -1) do
      assert_difference('Person.count', -people_count) do
        delete :destroy
      end
    end
    assert_redirected_to root_path
  end
end
