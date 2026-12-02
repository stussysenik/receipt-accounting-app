defmodule ReceiptAccountingWeb.Router do
  use ReceiptAccountingWeb, :router

  pipeline :browser do
    plug :accepts, ["html"]
    plug :fetch_session
    plug :fetch_live_flash
    plug :put_root_layout, html: {ReceiptAccountingWeb.Layouts, :root}
    plug :protect_from_forgery
    plug :put_secure_browser_headers
  end

  pipeline :api do
    plug :accepts, ["json"]
  end

  scope "/", ReceiptAccountingWeb do
    pipe_through :browser

    live "/", ReceiptLive.Index, :index
    live "/receipts/new", ReceiptLive.Index, :new
    live "/receipts/:id/edit", ReceiptLive.Index, :edit
  end
end
