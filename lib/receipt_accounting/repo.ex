defmodule ReceiptAccounting.Repo do
  use Ecto.Repo,
    otp_app: :receipt_accounting,
    adapter: Ecto.Adapters.SQLite3
end
