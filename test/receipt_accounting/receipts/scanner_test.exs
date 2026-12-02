defmodule ReceiptAccounting.Receipts.ScannerTest do
  use ExUnit.Case, async: true

  alias ReceiptAccounting.Receipts.Scanner

  test "parses total, tax, date, and merchant from text" do
    text = """
    Blue Bottle Coffee
    123 Main St
    2026-11-20
    Latte 5.50
    Tax 0.44
    Total 5.94
    """

    scan = Scanner.parse(text)

    assert scan.merchant == "Blue Bottle Coffee"
    assert scan.total_cents == 594
    assert scan.tax_cents == 44
    assert scan.purchased_on == ~D[2026-11-20]
  end

  test "returns nils when fields are missing" do
    scan = Scanner.parse("just some text")
    assert scan.total_cents == nil
    assert scan.tax_cents == nil
    assert scan.purchased_on == nil
  end
end
