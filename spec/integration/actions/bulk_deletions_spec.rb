# frozen_string_literal: true

require "spec_helper"

RSpec.describe "Background bulk delete progress", type: :request do
  include ActiveSupport::Testing::TimeHelpers

  let(:progress) { RailsAdminNext::BulkDeletion::Progress }
  let(:counts) { RailsAdminNext::BulkDeletion::Counts }
  let!(:players) { FactoryBot.create_list(:player, 4) }

  before do
    RailsAdminNext.config do |c|
      c.actions do
        dashboard
        index
        show
        bulk_delete { background_threshold 0 }
      end
    end
  end

  def submit_background_delete
    post bulk_action_path(bulk_action: "bulk_delete", model_name: "player", all_matching: "true")
    digest = Nokogiri::HTML(response.body).at_css("input[name=confirmed_digest]")["value"]
    delete bulk_delete_path(model_name: "player", all_matching: "true", confirmed_digest: digest)
  end

  def banners = Nokogiri::HTML(response.body).css("turbo-frame.bulk-deletion")

  def banner_text = banners.text.squish

  def started_id = session[:rails_admin_next_bulk_deletions].last

  it "shows a running banner with a progress bar on the list it returns to", :aggregate_failures do
    submit_background_delete
    get index_path(model_name: "player")

    expect(banners.size).to eq 1
    expect(banners.at_css("progress")).to be_present
    expect(banners.at_css("[data-controller=bulk-progress]")).to be_present
    expect(banner_text).to include("0 of 4")
    expect(banners.to_html).not_to include("style=")
  end

  it "shows the running banner on the dashboard and on another model's list too", :aggregate_failures do
    submit_background_delete
    get dashboard_path
    expect(banner_text).to include("0 of 4")

    get index_path(model_name: "team")
    expect(banner_text).to include("0 of 4")
  end

  it "shows the finished counts once, then no banner", :aggregate_failures do
    submit_background_delete
    perform_enqueued_jobs

    get index_path(model_name: "player")
    expect(banner_text).to include("4 deleted, 0 failed")
    expect(banners.at_css("[data-controller=bulk-progress]")).to be_nil

    get index_path(model_name: "player")
    expect(banners).to be_empty
  end

  it "adds the already-gone count when some records were gone" do
    submit_background_delete
    Player.where(id: players.first.id).delete_all
    perform_enqueued_jobs

    get index_path(model_name: "player")
    expect(banner_text).to include("3 deleted, 0 failed", "1 was already gone")
  end

  it "reports a slice that went quiet as stopped, with its partial counts and a link to the list", :aggregate_failures do
    submit_background_delete
    id = started_id
    progress.write_slice(id, 0, counts.new(deleted: 1, failed: 0, gone: 0), state: :running)
    travel 6.minutes

    get index_path(model_name: "player")
    expect(banner_text).to include("stopped", "1 deleted")
    expect(banners.at_css(".alert-success")).to be_nil
    expect(banner_text).not_to include("finished")
    expect(banners.at_css("a[href='#{index_path(model_name: "player")}']")).to be_present
    expect(banners.at_css("[data-controller=bulk-progress]")).to be_nil
    expect(Player.count).to eq 4
  end

  it "keeps the filter of the list the delete started from in the stopped banner's link" do
    post bulk_action_path(bulk_action: "bulk_delete", model_name: "player", all_matching: "true", query: players.first.name)
    digest = Nokogiri::HTML(response.body).at_css("input[name=confirmed_digest]")["value"]
    delete bulk_delete_path(model_name: "player", all_matching: "true", query: players.first.name, confirmed_digest: digest)
    progress.write_slice(started_id, 0, counts.zero, state: :errored)

    get dashboard_path
    expect(banners.at_css("a")["href"]).to eq index_path(model_name: "player", query: players.first.name)
  end

  it "reports a slice that recorded an error as stopped" do
    submit_background_delete
    progress.write_slice(started_id, 0, counts.new(deleted: 2, failed: 0, gone: 0), state: :errored)

    get index_path(model_name: "player")
    expect(banner_text).to include("stopped", "2 deleted")
  end

  it "renders the unavailable banner once its entry has expired, and none after", :aggregate_failures do
    submit_background_delete
    Rails.cache.clear

    get index_path(model_name: "player")
    expect(banner_text).to include("no longer available")
    get index_path(model_name: "player")
    expect(banners).to be_empty
  end

  it "renders a banner per delete in flight" do
    submit_background_delete
    submit_background_delete
    get index_path(model_name: "player")
    expect(banners.size).to eq 2
  end

  it "shows the background notice and no banner without a working cache", :aggregate_failures do
    allow(Rails).to receive(:cache).and_return(ActiveSupport::Cache::NullStore.new)
    submit_background_delete
    follow_redirect!

    expect(response.body).to include("4 Players are being deleted in the background.")
    expect(banners).to be_empty
  end

  describe "GET bulk_deletions/:id" do
    it "routes to the progress endpoint, not to a model named bulk_deletions" do
      expect(RailsAdminNext::Engine.routes.recognize_path("/bulk_deletions/abc")).to eq(controller: "rails_admin_next/bulk_deletions", action: "show", id: "abc")
    end

    it "answers an id in the caller's session with its banner frame and sets no session cookie", :aggregate_failures do
      submit_background_delete
      get bulk_deletion_path(started_id)

      expect(response).to have_http_status(:ok)
      expect(banner_text).to include("0 of 4")
      expect(response.headers["Set-Cookie"].to_s).not_to include("_session")
    end

    it "answers an id outside the caller's session with an empty frame", :aggregate_failures do
      id = progress.start(model_name: "Player", total: 4, refused: 0, slices: 1, list_path: nil)
      get bulk_deletion_path(id)

      expect(response).to have_http_status(:ok)
      expect(banners.size).to eq 1
      expect(banners.first.children).to be_empty
    end

    it "keeps the id in the session after polling a finished delete, so the next page still shows it" do
      submit_background_delete
      perform_enqueued_jobs
      get bulk_deletion_path(started_id)

      get index_path(model_name: "player")
      expect(banner_text).to include("4 deleted")
    end

    it "requires the admin authentication" do
      RailsAdminNext.config { |c| c.authenticate_with { warden.authenticate! scope: :user } }
      logout
      get bulk_deletion_path("abc")
      expect(response).to have_http_status(:redirect).or have_http_status(:unauthorized)
    end
  end
end
