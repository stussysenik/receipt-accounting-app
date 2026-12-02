defmodule ReceiptAccounting.Repo.Migrations.CreateReceipts do
  use Ecto.Migration

  def change do
    create table(:receipts) do
      add :merchant, :string
      add :total_cents, :integer
      add :tax_cents, :integer
      add :currency, :string, null: false, default: "USD"
      add :purchased_on, :date
      add :category, :string
      add :notes, :text
      add :image_path, :string
      add :scan_text, :text
      add :status, :string, null: false, default: "draft"

      timestamps(type: :utc_datetime)
    end

    create index(:receipts, [:status])
    create index(:receipts, [:purchased_on])
    create index(:receipts, [:category])
  end
end
