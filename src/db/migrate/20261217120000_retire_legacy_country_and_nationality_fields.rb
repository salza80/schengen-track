class RetireLegacyCountryAndNationalityFields < ActiveRecord::Migration[8.1]
  # Deploy the passport-only release first and verify recovery for unmatched profiles.
  # PostgreSQL drops the local indexes and foreign key along with their columns.
  def up
    remove_column :people, :nationality_id
    remove_column :users, :nationality_id
    remove_columns :countries, :visa_required, :biometric_required, :affiliate_booking_html
  end

  def down
    raise ActiveRecord::IrreversibleMigration, 'Restore retired values from the pre-migration backup if needed'
  end
end
