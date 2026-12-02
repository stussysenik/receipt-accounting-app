defmodule ReceiptAccounting.Receipts.Receipt do
  use Ecto.Schema
  import Ecto.Changeset

  @statuses ~w(draft scanned confirmed archived)
  @categories ~w(groceries dining transport office supplies utilities travel health other)

  schema "receipts" do
    field :merchant, :string
    field :total_cents, :integer
    field :tax_cents, :integer
    field :currency, :string, default: "USD"
    field :purchased_on, :date
    field :category, :string
    field :notes, :string
    field :image_path, :string
    field :scan_text, :string
    field :status, :string, default: "draft"

    timestamps(type: :utc_datetime)
  end

  def statuses, do: @statuses
  def categories, do: @categories

  def changeset(receipt, attrs) do
    receipt
    |> cast(attrs, [
      :merchant,
      :total_cents,
      :tax_cents,
      :currency,
      :purchased_on,
      :category,
      :notes,
      :image_path,
      :scan_text,
      :status
    ])
    |> validate_required([:status, :currency])
    |> validate_inclusion(:status, @statuses)
    |> validate_inclusion(:category, @categories ++ [nil])
    |> validate_length(:merchant, max: 160)
    |> validate_length(:currency, is: 3)
    |> validate_number(:total_cents, greater_than_or_equal_to: 0)
    |> validate_number(:tax_cents, greater_than_or_equal_to: 0)
  end
end
