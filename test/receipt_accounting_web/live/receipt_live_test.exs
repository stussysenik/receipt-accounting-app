defmodule ReceiptAccountingWeb.ReceiptLiveTest do
  use ReceiptAccountingWeb.ConnCase, async: true

  import Phoenix.LiveViewTest

  alias ReceiptAccounting.Receipts

  test "renders empty ledger", %{conn: conn} do
    {:ok, view, _html} = live(conn, ~p"/")
    assert has_element?(view, "h1", "Expenses, kept clear.")
    assert has_element?(view, "#receipts-empty")
  end

  test "creates receipt from form", %{conn: conn} do
    {:ok, view, _html} = live(conn, ~p"/receipts/new")

    view
    |> form("#receipt-form",
      receipt: %{
        merchant: "Stationery Co",
        total_cents: "12.30",
        currency: "USD",
        status: "confirmed",
        category: "office"
      }
    )
    |> render_submit()

    assert_patch(view, ~p"/receipts/1/edit")
    assert has_element?(view, "#receipts", "Stationery Co")
    assert [receipt] = Receipts.list_receipts()
    assert receipt.total_cents == 1230
    assert receipt.status == "confirmed"
  end
end
