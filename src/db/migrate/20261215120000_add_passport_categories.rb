class AddPassportCategories < ActiveRecord::Migration[8.1]
  def change
    create_table :passport_categories do |t|
      t.string :code, null: false, index: { unique: true }
      t.boolean :freedom_of_movement, null: false
      t.string :requirement, null: false
      t.string :revision, null: false
    end

    add_reference :people, :passport_category, foreign_key: true
  end
end
