defmodule ReceiptAccountingWeb.ReceiptLive.Index do
  use ReceiptAccountingWeb, :live_view

  alias ReceiptAccounting.Receipts
  alias ReceiptAccounting.Receipts.Receipt
  alias ReceiptAccounting.Receipts.Scanner

  @impl true
  def mount(_params, _session, socket) do
    receipts = Receipts.list_receipts()

    socket =
      socket
      |> assign(:page_title, "Receipts")
      |> assign(:filter_status, "all")
      |> assign(:filter_category, "all")
      |> assign(:selected_id, nil)
      |> assign(:summary, Receipts.summary(receipts))
      |> assign(:scan_error, nil)
      |> assign(:receipt, %Receipt{})
      |> assign(:form, to_form(Receipts.change_receipt(%Receipt{})))
      |> stream(:receipts, receipts)
      |> allow_upload(:image,
        accept: ~w(.jpg .jpeg .png .webp .heic),
        max_entries: 1,
        max_file_size: 10_000_000,
        auto_upload: true,
        progress: &handle_progress/3
      )

    {:ok, socket}
  end

  @impl true
  def handle_params(params, _uri, socket) do
    {:noreply, apply_action(socket, socket.assigns.live_action, params)}
  end

  defp apply_action(socket, :index, _params) do
    socket |> assign(:receipt, %Receipt{}) |> assign_form(Receipts.change_receipt(%Receipt{}))
  end

  defp apply_action(socket, :new, _params) do
    receipt = %Receipt{currency: "USD", status: "draft", purchased_on: Date.utc_today()}

    socket
    |> assign(:page_title, "New receipt")
    |> assign(:receipt, receipt)
    |> assign_form(Receipts.change_receipt(receipt))
  end

  defp apply_action(socket, :edit, %{"id" => id}) do
    receipt = Receipts.get_receipt!(id)

    socket
    |> assign(:page_title, "Edit receipt")
    |> assign(:receipt, receipt)
    |> assign(:selected_id, receipt.id)
    |> assign_form(Receipts.change_receipt(receipt))
  end

  @impl true
  def handle_event("validate", %{"receipt" => params}, socket) do
    changeset =
      socket.assigns.receipt
      |> Receipts.change_receipt(normalize_params(params))
      |> Map.put(:action, :validate)

    {:noreply, assign_form(socket, changeset)}
  end

  def handle_event("save", %{"receipt" => params}, socket) do
    save_receipt(socket, socket.assigns.receipt, normalize_params(params))
  end

  def handle_event("filter", %{"status" => status, "category" => category}, socket) do
    {:noreply,
     socket
     |> assign(:filter_status, status)
     |> assign(:filter_category, category)
     |> reload_receipts()}
  end

  def handle_event("select", %{"id" => id}, socket) do
    id = String.to_integer(id)
    receipt = Receipts.get_receipt!(id)

    {:noreply,
     socket
     |> assign(:selected_id, id)
     |> assign(:receipt, receipt)
     |> assign(:page_title, "Receipt")
     |> assign_form(Receipts.change_receipt(receipt))}
  end

  def handle_event("delete", %{"id" => id}, socket) do
    receipt = Receipts.get_receipt!(id)
    {:ok, _} = Receipts.delete_receipt(receipt)

    {:noreply,
     socket
     |> put_flash(:info, "Receipt deleted")
     |> stream_delete(:receipts, receipt)
     |> assign(:receipt, %Receipt{})
     |> assign(:selected_id, nil)
     |> assign_form(Receipts.change_receipt(%Receipt{}))
     |> reload_receipts(reset: false)
     |> push_patch(to: ~p"/")}
  end

  def handle_event("cancel-upload", %{"ref" => ref}, socket) do
    {:noreply, cancel_upload(socket, :image, ref)}
  end

  defp save_receipt(socket, %Receipt{id: nil}, params) do
    case Receipts.create_receipt(params) do
      {:ok, receipt} ->
        {:noreply,
         socket
         |> put_flash(:info, "Receipt saved")
         |> assign(:receipt, receipt)
         |> assign(:selected_id, receipt.id)
         |> assign_form(Receipts.change_receipt(receipt))
         |> reload_receipts()
         |> push_patch(to: ~p"/receipts/#{receipt}/edit")}

      {:error, changeset} ->
        {:noreply, assign_form(socket, changeset)}
    end
  end

  defp save_receipt(socket, %Receipt{} = receipt, params) do
    case Receipts.update_receipt(receipt, params) do
      {:ok, receipt} ->
        {:noreply,
         socket
         |> put_flash(:info, "Receipt saved")
         |> assign(:receipt, receipt)
         |> assign(:selected_id, receipt.id)
         |> assign_form(Receipts.change_receipt(receipt))
         |> reload_receipts()}

      {:error, changeset} ->
        {:noreply, assign_form(socket, changeset)}
    end
  end

  defp handle_progress(:image, entry, socket) when entry.done? do
    path = consume_uploaded_entry(socket, entry, &store_upload/1)

    attrs =
      socket.assigns.form.params
      |> Kernel.||(%{})
      |> Map.merge(%{"image_path" => path, "status" => "draft"})

    socket =
      case Scanner.scan(Path.join([:code.priv_dir(:receipt_accounting), "static", path])) do
        {:ok, scan} ->
          attrs =
            attrs
            |> maybe_put("scan_text", scan.text)
            |> maybe_put("merchant", scan.merchant)
            |> maybe_put("total_cents", scan.total_cents)
            |> maybe_put("tax_cents", scan.tax_cents)
            |> maybe_put("purchased_on", scan.purchased_on && Date.to_iso8601(scan.purchased_on))
            |> maybe_put("currency", scan.currency)
            |> Map.put("status", if(scan.text == "", do: "draft", else: "scanned"))

          socket
          |> assign(:scan_error, nil)
          |> assign_form(Receipts.change_receipt(socket.assigns.receipt, attrs))

        {:error, reason} ->
          socket
          |> assign(:scan_error, reason)
          |> assign_form(Receipts.change_receipt(socket.assigns.receipt, attrs))
      end

    {:noreply, socket}
  end

  defp handle_progress(:image, _entry, socket), do: {:noreply, socket}

  defp store_upload(%{path: path}) do
    dest_dir = Path.join([:code.priv_dir(:receipt_accounting), "static", "uploads", "receipts"])
    File.mkdir_p!(dest_dir)
    ext = path |> Path.extname() |> String.downcase()
    ext = if ext in [".jpg", ".jpeg", ".png", ".webp", ".heic"], do: ext, else: ".jpg"
    name = "#{System.unique_integer([:positive])}#{ext}"
    dest = Path.join(dest_dir, name)
    File.cp!(path, dest)
    {:ok, "/uploads/receipts/#{name}"}
  end

  defp reload_receipts(socket, opts \\ []) do
    receipts =
      Receipts.list_receipts(
        status: socket.assigns.filter_status,
        category: socket.assigns.filter_category
      )

    reset? = Keyword.get(opts, :reset, true)

    socket
    |> assign(:summary, Receipts.summary(Receipts.list_receipts()))
    |> then(fn s -> if reset?, do: stream(s, :receipts, receipts, reset: true), else: s end)
  end

  defp assign_form(socket, %Ecto.Changeset{} = changeset),
    do: assign(socket, :form, to_form(changeset))

  defp normalize_params(params) do
    params
    |> normalize_money("total_cents")
    |> normalize_money("tax_cents")
    |> empty_to_nil("merchant")
    |> empty_to_nil("category")
    |> empty_to_nil("notes")
    |> empty_to_nil("purchased_on")
  end

  defp normalize_money(params, key) do
    case Map.get(params, key) do
      nil ->
        params

      "" ->
        Map.put(params, key, nil)

      value when is_integer(value) ->
        params

      value when is_binary(value) ->
        cleaned = value |> String.replace(~r/[^0-9.,-]/, "") |> String.replace(",", "")

        case Float.parse(cleaned) do
          {n, _} -> Map.put(params, key, round(n * 100))
          _ -> params
        end
    end
  end

  defp empty_to_nil(params, key) do
    case Map.get(params, key) do
      "" -> Map.put(params, key, nil)
      other when is_binary(other) -> Map.put(params, key, String.trim(other))
      _ -> params
    end
  end

  defp maybe_put(attrs, _k, nil), do: attrs
  defp maybe_put(attrs, _k, ""), do: attrs

  defp maybe_put(attrs, k, v) do
    case Map.get(attrs, k) do
      nil -> Map.put(attrs, k, v)
      "" -> Map.put(attrs, k, v)
      _ -> attrs
    end
  end

  @impl true
  def render(assigns) do
    ~H"""
    <Layouts.app flash={@flash}>
      <div class="ra-shell">
        <header class="ra-header">
          <div>
            <p class="ra-kicker">receipt accounting</p>
            <h1 class="ra-title">Expenses, kept clear.</h1>
          </div>
          <div class="ra-header-actions">
            <.link patch={~p"/receipts/new"} class="ra-btn ra-btn-primary">scan receipt</.link>
          </div>
        </header>

        <section class="ra-stats" aria-label="Summary">
          <div class="ra-stat">
            <span class="ra-stat-value">{@summary.count}</span>
            <span class="ra-stat-label">receipts</span>
          </div>
          <div class="ra-stat">
            <span class="ra-stat-value">{@summary.confirmed_count}</span>
            <span class="ra-stat-label">confirmed</span>
          </div>
          <div class="ra-stat">
            <span class="ra-stat-value">{money(@summary.total_cents, "USD")}</span>
            <span class="ra-stat-label">confirmed total</span>
          </div>
        </section>

        <section class="ra-toolbar">
          <form phx-change="filter" class="ra-filters" id="receipt-filters">
            <label class="ra-filter">
              <span>status</span>
              <select name="status" class="ra-select">
                <option value="all" selected={@filter_status == "all"}>all</option>
                <option :for={s <- Receipt.statuses()} value={s} selected={@filter_status == s}>
                  {s}
                </option>
              </select>
            </label>
            <label class="ra-filter">
              <span>category</span>
              <select name="category" class="ra-select">
                <option value="all" selected={@filter_category == "all"}>all</option>
                <option :for={c <- Receipt.categories()} value={c} selected={@filter_category == c}>
                  {c}
                </option>
              </select>
            </label>
          </form>
        </section>

        <div class="ra-main">
          <section class="ra-list-panel" aria-label="Receipts">
            <div class="ra-panel-head">
              <h2>ledger</h2>
              <span class="ra-muted">{@summary.count} items</span>
            </div>
            <div id="receipts" phx-update="stream" class="ra-list">
              <div class="ra-empty hidden only:block" id="receipts-empty">
                <p class="ra-empty-title">no receipts yet</p>
                <p class="ra-muted">Scan or upload a receipt to start tracking expenses.</p>
              </div>
              <button
                :for={{id, receipt} <- @streams.receipts}
                id={id}
                type="button"
                phx-click="select"
                phx-value-id={receipt.id}
                class={["ra-row", @selected_id == receipt.id && "is-selected"]}
              >
                <div class="ra-row-main">
                  <span class="ra-row-merchant">{receipt.merchant || "unnamed receipt"}</span>
                  <span class="ra-row-meta">
                    {format_date(receipt.purchased_on)} · {receipt.category || "uncategorized"}
                  </span>
                </div>
                <div class="ra-row-side">
                  <span class="ra-row-amount">{money(receipt.total_cents, receipt.currency)}</span>
                  <span class={["ra-badge", "ra-badge-" <> receipt.status]}>{receipt.status}</span>
                </div>
              </button>
            </div>
          </section>

          <section class="ra-detail-panel" aria-label="Receipt detail">
            <.receipt_form
              form={@form}
              receipt={@receipt}
              uploads={@uploads}
              scan_error={@scan_error}
            />
          </section>
        </div>
      </div>
    </Layouts.app>
    """
  end

  attr :form, :any, required: true
  attr :receipt, :any, required: true
  attr :uploads, :any, required: true
  attr :scan_error, :any, default: nil

  def receipt_form(assigns) do
    ~H"""
    <div class="ra-panel-head">
      <h2>{if @receipt.id, do: "receipt detail", else: "new receipt"}</h2>
      <span class="ra-muted">{if @receipt.id, do: "##{@receipt.id}", else: "draft"}</span>
    </div>

    <.form for={@form} id="receipt-form" phx-change="validate" phx-submit="save" class="ra-form">
      <div class="ra-upload" id="receipt-upload">
        <label class="ra-upload-label" for={@uploads.image.ref}>
          <span class="ra-upload-title">receipt image</span>
          <span class="ra-muted">upload to scan with tesseract</span>
        </label>
        <.live_file_input upload={@uploads.image} class="ra-file-input" />
        <div :for={entry <- @uploads.image.entries} class="ra-upload-entry">
          <div class="ra-upload-meta">
            <span>{entry.client_name}</span>
            <span class="ra-muted">{entry.progress}%</span>
          </div>
          <div class="ra-progress">
            <div class="ra-progress-bar" style={"width: #{entry.progress}%"}></div>
          </div>
          <button type="button" phx-click="cancel-upload" phx-value-ref={entry.ref} class="ra-link">
            cancel
          </button>
          <p :for={err <- upload_errors(@uploads.image, entry)} class="ra-error">
            {upload_error_text(err)}
          </p>
        </div>
        <p :if={@scan_error} class="ra-error">scan: {@scan_error}</p>
        <img
          :if={@receipt.image_path}
          src={@receipt.image_path}
          alt="Receipt image"
          class="ra-preview"
        />
      </div>

      <div class="ra-grid">
        <label class="ra-field">
          <span>merchant</span>
          <input
            type="text"
            name={@form[:merchant].name}
            id={@form[:merchant].id}
            value={@form[:merchant].value}
            class="ra-input"
            placeholder="merchant name"
          />
        </label>
        <label class="ra-field">
          <span>date</span>
          <input
            type="date"
            name={@form[:purchased_on].name}
            id={@form[:purchased_on].id}
            value={date_value(@form[:purchased_on].value)}
            class="ra-input"
          />
        </label>
        <label class="ra-field">
          <span>total</span>
          <input
            type="text"
            name={@form[:total_cents].name}
            id={@form[:total_cents].id}
            value={money_input(@form[:total_cents].value)}
            class="ra-input"
            inputmode="decimal"
            placeholder="0.00"
          />
        </label>
        <label class="ra-field">
          <span>tax</span>
          <input
            type="text"
            name={@form[:tax_cents].name}
            id={@form[:tax_cents].id}
            value={money_input(@form[:tax_cents].value)}
            class="ra-input"
            inputmode="decimal"
            placeholder="0.00"
          />
        </label>
        <label class="ra-field">
          <span>currency</span>
          <input
            type="text"
            name={@form[:currency].name}
            id={@form[:currency].id}
            value={@form[:currency].value || "USD"}
            class="ra-input"
            maxlength="3"
          />
        </label>
        <label class="ra-field">
          <span>category</span>
          <select name={@form[:category].name} id={@form[:category].id} class="ra-input">
            <option value="">uncategorized</option>
            <option
              :for={c <- Receipt.categories()}
              value={c}
              selected={to_string(@form[:category].value) == c}
            >
              {c}
            </option>
          </select>
        </label>
        <label class="ra-field">
          <span>status</span>
          <select name={@form[:status].name} id={@form[:status].id} class="ra-input">
            <option
              :for={s <- Receipt.statuses()}
              value={s}
              selected={to_string(@form[:status].value) == s}
            >
              {s}
            </option>
          </select>
        </label>
      </div>

      <label class="ra-field">
        <span>notes</span>
        <textarea
          name={@form[:notes].name}
          id={@form[:notes].id}
          class="ra-input ra-textarea"
          rows="3"
        >{@form[:notes].value}</textarea>
      </label>

      <details :if={@form[:scan_text].value && @form[:scan_text].value != ""} class="ra-scan-text">
        <summary>scanned text</summary>
        <pre>{@form[:scan_text].value}</pre>
        <input type="hidden" name={@form[:scan_text].name} value={@form[:scan_text].value} />
      </details>
      <input
        :if={!(@form[:scan_text].value && @form[:scan_text].value != "")}
        type="hidden"
        name={@form[:scan_text].name}
        value={@form[:scan_text].value}
      />
      <input type="hidden" name={@form[:image_path].name} value={@form[:image_path].value} />

      <div class="ra-form-actions">
        <button type="submit" class="ra-btn ra-btn-primary">save receipt</button>
        <button
          :if={@receipt.id}
          type="button"
          phx-click="delete"
          phx-value-id={@receipt.id}
          data-confirm="Delete this receipt?"
          class="ra-btn ra-btn-quiet"
        >
          delete
        </button>
      </div>
    </.form>
    """
  end

  defp money(nil, currency), do: "— #{currency}"

  defp money(cents, currency) when is_integer(cents),
    do: "#{currency} #{:erlang.float_to_binary(cents / 100, decimals: 2)}"

  defp money(_, currency), do: "— #{currency}"

  defp money_input(nil), do: ""
  defp money_input(""), do: ""

  defp money_input(cents) when is_integer(cents),
    do: :erlang.float_to_binary(cents / 100, decimals: 2)

  defp money_input(value), do: value

  defp format_date(nil), do: "no date"
  defp format_date(%Date{} = d), do: Calendar.strftime(d, "%b %d, %Y")

  defp date_value(nil), do: ""
  defp date_value(%Date{} = d), do: Date.to_iso8601(d)
  defp date_value(v), do: v

  defp upload_error_text(:too_large), do: "file too large"
  defp upload_error_text(:not_accepted), do: "unsupported file type"
  defp upload_error_text(:too_many_files), do: "one image at a time"
  defp upload_error_text(_), do: "upload failed"
end
