class AddResolutionNoteToTickets < ActiveRecord::Migration[8.1]
  def change
    add_column :tickets, :resolution_note, :text
  end
end
