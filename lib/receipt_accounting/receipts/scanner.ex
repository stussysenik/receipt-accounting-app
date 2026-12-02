defmodule ReceiptAccounting.Receipts.Scanner do
  @moduledoc false

  @type scan_result :: %{
          text: String.t(),
          merchant: String.t() | nil,
          total_cents: integer() | nil,
          tax_cents: integer() | nil,
          purchased_on: Date.t() | nil,
          currency: String.t()
        }

  @spec scan(Path.t()) :: {:ok, scan_result()} | {:error, String.t()}
  def scan(image_path) when is_binary(image_path) do
    with :ok <- ensure_file(image_path),
         {:ok, text} <- ocr(image_path) do
      {:ok, parse(text)}
    end
  end

  def parse(text) when is_binary(text) do
    clean = String.trim(text)

    %{
      text: clean,
      merchant: detect_merchant(clean),
      total_cents: detect_total_cents(clean),
      tax_cents: detect_tax_cents(clean),
      purchased_on: detect_date(clean),
      currency: "USD"
    }
  end

  defp ensure_file(path) do
    if File.regular?(path), do: :ok, else: {:error, "image file not found"}
  end

  defp ocr(path) do
    case System.find_executable("tesseract") do
      nil ->
        {:error, "tesseract not installed"}

      exe ->
        case System.cmd(exe, [path, "stdout"], stderr_to_stdout: true) do
          {out, 0} -> {:ok, out}
          {out, _} -> {:error, "scan failed: #{String.slice(out, 0, 200)}"}
        end
    end
  rescue
    e -> {:error, "scan failed: #{Exception.message(e)}"}
  end

  defp detect_merchant(text) do
    text
    |> String.split(~r/\r?\n/, trim: true)
    |> Enum.map(&String.trim/1)
    |> Enum.reject(&(&1 == ""))
    |> Enum.reject(&looks_like_money_line?/1)
    |> Enum.reject(&looks_like_date_line?/1)
    |> Enum.find_value(fn line ->
      cond do
        String.length(line) < 3 -> nil
        String.match?(line, ~r/^[\W\d_]+$/) -> nil
        String.match?(line, ~r/\b(receipt|invoice|tax|total|subtotal|change|cash|card)\b/i) -> nil
        true -> line |> String.slice(0, 80)
      end
    end)
  end

  defp detect_total_cents(text) do
    amount =
      Regex.scan(
        ~r/(?:grand\s+total|amount\s+due|total|balance\s+due)\D{0,12}([0-9][0-9,]*[.,][0-9]{2})/i,
        text
      )
      |> List.last()
      |> case do
        [_, v] -> v
        _ -> nil
      end

    amount = amount || fallback_largest_amount(text)
    money_to_cents(amount)
  end

  defp detect_tax_cents(text) do
    Regex.scan(~r/(?:tax|vat|gst)\D{0,12}([0-9][0-9,]*[.,][0-9]{2})/i, text)
    |> List.last()
    |> case do
      [_, v] -> money_to_cents(v)
      _ -> nil
    end
  end

  defp fallback_largest_amount(text) do
    Regex.scan(~r/\b([0-9][0-9,]*[.,][0-9]{2})\b/, text)
    |> Enum.map(fn [_, v] -> v end)
    |> Enum.max_by(&money_to_cents_or_zero/1, fn -> nil end)
  end

  defp money_to_cents(nil), do: nil

  defp money_to_cents(value) when is_binary(value) do
    normalized =
      value
      |> String.replace(",", "")
      |> String.replace(" ", "")

    case Float.parse(normalized) do
      {n, _} when n >= 0 -> round(n * 100)
      _ -> nil
    end
  end

  defp money_to_cents_or_zero(v), do: money_to_cents(v) || 0

  defp detect_date(text) do
    patterns = [
      ~r/\b(\d{4})-(\d{2})-(\d{2})\b/,
      ~r/\b(\d{1,2})[\/.-](\d{1,2})[\/.-](\d{4})\b/,
      ~r/\b(\d{1,2})[\/.-](\d{1,2})[\/.-](\d{2})\b/
    ]

    Enum.find_value(patterns, fn pat -> pat |> Regex.run(text) |> parse_date_match() end)
  end

  defp parse_date_match([_, y, m, d]) when byte_size(y) == 4, do: build_date(y, m, d)

  defp parse_date_match([_, m, d, y]) when byte_size(y) == 4 do
    build_date(y, m, d) || build_date(y, d, m)
  end

  defp parse_date_match([_, m, d, y]) when byte_size(y) == 2 do
    year = "20" <> y
    build_date(year, m, d) || build_date(year, d, m)
  end

  defp parse_date_match(_), do: nil

  defp build_date(y, m, d) do
    with {yi, ""} <- Integer.parse(y),
         {mi, ""} <- Integer.parse(m),
         {di, ""} <- Integer.parse(d),
         {:ok, date} <- Date.new(yi, mi, di) do
      date
    else
      _ -> nil
    end
  end

  defp looks_like_money_line?(line), do: String.match?(line, ~r/\d+[.,]\d{2}/)

  defp looks_like_date_line?(line),
    do: String.match?(line, ~r/\b\d{1,4}[\/.-]\d{1,2}[\/.-]\d{1,4}\b/)
end
