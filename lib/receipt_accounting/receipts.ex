defmodule ReceiptAccounting.Receipts do
  import Ecto.Query, warn: false

  alias ReceiptAccounting.Repo
  alias ReceiptAccounting.Receipts.Receipt

  def list_receipts(opts \\ []) do
    status = Keyword.get(opts, :status)
    category = Keyword.get(opts, :category)

    Receipt
    |> maybe_where_status(status)
    |> maybe_where_category(category)
    |> order_by([r], desc: r.inserted_at, desc: r.id)
    |> Repo.all()
  end

  def get_receipt!(id), do: Repo.get!(Receipt, id)

  def change_receipt(%Receipt{} = receipt, attrs \\ %{}) do
    Receipt.changeset(receipt, attrs)
  end

  def create_receipt(attrs \\ %{}) do
    %Receipt{}
    |> Receipt.changeset(attrs)
    |> Repo.insert()
  end

  def update_receipt(%Receipt{} = receipt, attrs) do
    receipt
    |> Receipt.changeset(attrs)
    |> Repo.update()
  end

  def delete_receipt(%Receipt{} = receipt), do: Repo.delete(receipt)

  def summary(receipts) when is_list(receipts) do
    confirmed = Enum.filter(receipts, &(&1.status == "confirmed"))

    %{
      count: length(receipts),
      confirmed_count: length(confirmed),
      total_cents: Enum.reduce(confirmed, 0, fn r, acc -> acc + (r.total_cents || 0) end),
      tax_cents: Enum.reduce(confirmed, 0, fn r, acc -> acc + (r.tax_cents || 0) end)
    }
  end

  defp maybe_where_status(query, nil), do: query
  defp maybe_where_status(query, "all"), do: query
  defp maybe_where_status(query, status), do: where(query, [r], r.status == ^status)

  defp maybe_where_category(query, nil), do: query
  defp maybe_where_category(query, "all"), do: query
  defp maybe_where_category(query, category), do: where(query, [r], r.category == ^category)
end
