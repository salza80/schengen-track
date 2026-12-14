class AddBiometricRequiredToCountries < ActiveRecord::Migration[8.1]
  def change
    # Deployment runs db:update_countries after migration to populate existing rows.
    add_column :countries, :biometric_required, :boolean, null: false, default: false
  end
end
