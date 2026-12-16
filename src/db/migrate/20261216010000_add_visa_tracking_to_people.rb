class AddVisaTrackingToPeople < ActiveRecord::Migration[8.1]
  def change
    add_column :people, :visa_tracking_enabled, :boolean
  end
end
