# frozen_string_literal: true

require "spec_helper"

RSpec.describe "BulkDelete action", type: :request do
  subject { page }

  describe "confirmation page" do
    before do
      @players = FactoryBot.create_list(:player, 2)
    end

    it "shows names of to-be-deleted players" do
      post(bulk_action_path(bulk_action: "bulk_delete", model_name: "player", bulk_ids: @players.collect(&:id)))
      @players.each { |player| expect(response.body).to include(player.name) }
    end

    it "redirects to list when all of the records is already deleted" do
      expect(Player.count).to eq @players.length
      player_ids = [@players.first.id]
      @players.first.destroy # delete selected object before send request to show bulk_delete confirmation.

      post(bulk_action_path(bulk_action: "bulk_delete", model_name: "player", bulk_ids: player_ids))
      expect(response.response_code).to eq 302

      index_url = response.headers["Location"]
      expect(URI.parse(index_url).path).to eq(index_path(model_name: "player"))
      visit index_url

      is_expected.to have_no_content(@players.first.name)
      is_expected.to have_content(@players.last.name)
    end

    it "says nothing was left for a DELETE request whose records are already deleted" do
      expect(Player.count).to eq @players.length
      player_ids = [@players.first.id]
      @players.first.destroy # delete selected object before send request to delete it.

      delete(bulk_delete_path(bulk_action: "bulk_delete", model_name: "player", bulk_ids: player_ids))
      expect(response.response_code).to eq 302
      expect(flash[:notice]).to eq "Nothing was left to delete"
      expect(flash[:error]).to be_nil
    end

    it "says nothing was left for a DELETE request without bulk_ids" do
      expect(Player.count).to eq @players.length
      delete(bulk_delete_path(bulk_action: "bulk_delete", model_name: "player", bulk_ids: ""))
      expect(response.response_code).to eq 302
      expect(flash[:notice]).to eq "Nothing was left to delete"
    end
  end

  describe "flash wording" do
    let(:players) { FactoryBot.create_list(:player, 2) }

    before do
      RailsAdminNext.config Player do
        label "Squad member"
        label_plural "Squad"
      end
    end

    it "uses the configured plural label for several records" do
      delete(bulk_delete_path(bulk_action: "bulk_delete", model_name: "player", bulk_ids: players.map(&:id)))
      expect(flash[:success]).to eq("2 Squad successfully deleted")
    end

    it "uses the configured plural label for failed records" do
      allow_any_instance_of(Player).to receive(:destroy_hook) { raise ActiveRecord::InvalidForeignKey, "referenced" }
      delete(bulk_delete_path(bulk_action: "bulk_delete", model_name: "player", bulk_ids: players.map(&:id)))
      expect(flash[:error]).to eq("2 Squad failed to be deleted")
    end

    it "keeps the singular label for one record" do
      delete(bulk_delete_path(bulk_action: "bulk_delete", model_name: "player", bulk_ids: [players.first.id]))
      expect(flash[:success]).to eq("1 Squad member successfully deleted")
    end

    it "follows a translated plural" do
      I18n.backend.store_translations(:en, activerecord: {models: {team: {one: "Squad member", other: "Squad"}}})
      teams = FactoryBot.create_list(:team, 2)
      delete(bulk_delete_path(bulk_action: "bulk_delete", model_name: "team", bulk_ids: teams.map(&:id)))
      expect(flash[:success]).to eq("2 Squad successfully deleted")
    ensure
      I18n.reload!
    end
  end

  describe "with a scope tab selected" do
    let!(:red_team) { FactoryBot.create(:team, name: "Red Sox", color: "red") }
    let!(:white_team) { FactoryBot.create(:team, name: "White Sox", color: "white") }

    before do
      RailsAdminNext.config Team do
        list do
          scopes [nil, :red, :white]
        end
      end
    end

    it "lists only the records in that tab on the confirmation page" do
      post(bulk_action_path(bulk_action: "bulk_delete", model_name: "team", scope: "red", bulk_ids: [red_team.id, white_team.id]))
      expect(response.body).to include("Red Sox")
      expect(response.body).not_to include("White Sox")
    end

    it "carries the tab into the confirmation form" do
      post(bulk_action_path(bulk_action: "bulk_delete", model_name: "team", scope: "red", bulk_ids: [red_team.id, white_team.id]))
      form_action = Nokogiri::HTML(response.body).at_css("form[action*='bulk_delete']")["action"]
      expect(Rack::Utils.parse_nested_query(URI.parse(form_action).query)).to include("scope" => "red")
    end

    it "destroys only the records in that tab, whatever ids are submitted" do
      delete(bulk_delete_path(model_name: "team", scope: "red", bulk_ids: [red_team.id, white_team.id]))
      expect(flash[:success]).to match(/1 Team successfully deleted/i)
      expect(Team.where(id: red_team.id)).not_to exist
      expect(Team.where(id: white_team.id)).to exist
    end
  end

  context "on destroy" do
    before do
      @players = Array.new(3) { FactoryBot.create(:player) }
      @delete_ids = @players[0..1].collect(&:id)

      # NOTE: This uses an internal, unsupported capybara API which could break at any moment. We
      # should refactor this test so that it either A) uses capybara's supported API (only GET
      # requests via visit) or B) just uses Rack::Test (and doesn't use capybara for browser
      # interaction like click_button).
      page.driver.browser.reset_host!
      page.driver.browser.process :post, bulk_action_path(:bulk_action => "bulk_delete", :model_name => "player", :bulk_ids => @delete_ids, "_method" => "post")
      click_button "Yes, I'm sure"
    end

    it "does not contain deleted records" do
      expect(RailsAdminNext::AbstractModel.new("Player").all.pluck(:id)).to eq([@players[2].id])
      expect(page).to have_selector(".alert-success", text: "2 Players successfully deleted")
    end
  end

  context "on cancel" do
    before do
      @players = Array.new(3) { FactoryBot.create(:player) }
      @delete_ids = @players[0..1].collect(&:id)

      visit index_path(model_name: "player")
      @delete_ids.each { |id| find(%(input[name="bulk_ids[]"][value="#{id}"])).click }
      click_button "Selected items"
      click_link "Delete selected Players"
    end

    it "does not delete records", js: true do
      find_button("Cancel").trigger("click")
      is_expected.to have_text "No actions were taken"
      expect(RailsAdminNext::AbstractModel.new("Player").count).to eq(3)
    end
  end

  context "with a record restricted by dependent: :restrict_with_exception", active_record: true do
    # Created before the deletable one so it sorts first under the default primary-key
    # order: the batch has to survive the raise and still reach the records behind it.
    let!(:restricted) { FactoryBot.create(:player, team: FactoryBot.create(:exception_restricted_team)).team }
    let!(:deletable) { FactoryBot.create :exception_restricted_team }

    it "deletes the unrestricted records and reports the restricted ones" do
      delete(bulk_delete_path(bulk_action: "bulk_delete", model_name: "exception_restricted_team", bulk_ids: [restricted.id, deletable.id]))

      expect(response.response_code).to eq 302
      expect(flash[:success]).to match(/1 Exception restricted team successfully deleted/i)
      expect(flash[:error]).to match(/1 Exception restricted team failed to be deleted/i)
      expect(Team.where(id: deletable.id)).not_to exist
      expect(Team.where(id: restricted.id)).to exist
    end

    it "reports every record when all of them are restricted" do
      also_restricted = FactoryBot.create(:player, team: FactoryBot.create(:exception_restricted_team)).team

      delete(bulk_delete_path(bulk_action: "bulk_delete", model_name: "exception_restricted_team", bulk_ids: [restricted.id, also_restricted.id]))

      expect(flash[:success]).to be_nil
      expect(flash[:error]).to match(/2 Exception restricted teams failed to be deleted/i)
      expect(Team.where(id: [restricted.id, also_restricted.id]).count).to eq 2
    end

    it "records nothing for the restricted record" do
      RailsAdminNext.config do |config|
        config.audit_with :paper_trail
      end
      expect_any_instance_of(RailsAdminNext::Extensions::PaperTrail::AuditingAdapter).to receive(:delete_object).once

      delete(bulk_delete_path(bulk_action: "bulk_delete", model_name: "exception_restricted_team", bulk_ids: [deletable.id, restricted.id]))
    end
  end

  context "when a foreign key refuses one destroy", active_record: true do
    # Created in this order so the refused record is destroyed first in the id-descending batch.
    let!(:deletable) { FactoryBot.create(:player) }
    let!(:referenced) { FactoryBot.create(:player) }

    before do
      allow_any_instance_of(Player).to receive(:destroy_hook) do |player|
        raise ActiveRecord::InvalidForeignKey, "referenced" if player.id == referenced.id
      end
    end

    it "deletes the records after it and reports the refused one", :aggregate_failures do
      delete(bulk_delete_path(bulk_action: "bulk_delete", model_name: "player", bulk_ids: [deletable.id, referenced.id]))

      expect(flash[:success]).to match(/1 Player successfully deleted/)
      expect(flash[:error]).to match(/1 Player failed to be deleted/)
      expect(Player.all).to eq [referenced]
    end
  end

  context "when the audit adapter raises a refusal error after the destroy", active_record: true do
    let!(:player) { FactoryBot.create(:player) }

    before do
      RailsAdminNext.config do |config|
        config.audit_with :paper_trail
      end
      allow_any_instance_of(RailsAdminNext::Extensions::PaperTrail::AuditingAdapter).to receive(:delete_object).and_raise(ActiveRecord::RecordNotDestroyed)
    end

    it "lets the error escape instead of reporting the deleted record as refused" do
      expect {
        delete(bulk_delete_path(bulk_action: "bulk_delete", model_name: "player", bulk_ids: [player.id]))
      }.to raise_error(ActiveRecord::RecordNotDestroyed)
    end
  end

  context "when a destroy raises an unexpected error mid-batch", active_record: true do
    # Created in reverse: the batch runs in the list's default id-descending order.
    let!(:failing) { FactoryBot.create(:player) }
    let!(:destroyed_first) { FactoryBot.create(:player) }

    before do
      RailsAdminNext.config do |config|
        config.audit_with :paper_trail
      end
      allow_any_instance_of(Player).to receive(:destroy_hook) do |player|
        raise ActiveRecord::StatementInvalid, "boom" if player.id == failing.id
      end
    end

    it "audits the records destroyed before the error" do
      audited = []
      allow_any_instance_of(RailsAdminNext::Extensions::PaperTrail::AuditingAdapter).to receive(:delete_object) { |_adapter, object| audited << object.id }

      expect {
        delete(bulk_delete_path(bulk_action: "bulk_delete", model_name: "player", bulk_ids: [destroyed_first.id, failing.id]))
      }.to raise_error(ActiveRecord::StatementInvalid, "boom")

      expect(Player.where(id: destroyed_first.id)).not_to exist
      expect(audited).to eq [destroyed_first.id]
    end
  end

  # The confirmation form's own fields, submitted the way the browser would.
  def confirmation_fields(button: nil)
    form = Nokogiri::HTML(response.body).at_css("form[action*='bulk_delete']")
    pairs = form.css("input[type=hidden]:not([name=_method])").map { [it["name"], it["value"].to_s] }
    pairs << [button, ""] if button
    [form["action"], Rack::Utils.parse_nested_query(URI.encode_www_form(pairs))]
  end

  def submit_confirmation(button: nil)
    action, fields = confirmation_fields(button:)
    delete(action, params: fields)
  end

  def hidden_value(name)
    Nokogiri::HTML(response.body).at_css("form[action*='bulk_delete'] input[type=hidden][name='#{name}']")&.[]("value")
  end

  def summary = Nokogiri::HTML(response.body).at_css(".bulk-delete-summary").text.squish

  describe "acting on every matching record" do
    let!(:smiths) { %w[Alice Bea Carol].map { FactoryBot.create :player, name: "#{it} Smithfield" } }
    let!(:outsiders) { %w[Dora Erin].map { FactoryBot.create :player, name: "#{it} Outsider" } }
    let(:flagged) { {all_matching: "true", query: "Smithfield"} }

    def confirm_all_matching(**params)
      post(bulk_action_path(bulk_action: "bulk_delete", model_name: "player", **flagged, **params))
    end

    it "confirms the count and the filter, and deletes the matching records", :aggregate_failures do
      confirm_all_matching

      expect(response.body).to include("3 Players will be deleted")
      (smiths + outsiders).each { expect(response.body).not_to include(it.name) }
      expect(Nokogiri::HTML(response.body).css("input[name='bulk_ids[]']")).to be_empty
      expect(hidden_value("all_matching")).to eq "true"
      expect(hidden_value("query")).to eq "Smithfield"
      expect(hidden_value("confirmed_digest")).to match(/\A\h{64}\z/)

      submit_confirmation
      expect(flash[:success]).to eq "3 Players successfully deleted"
      expect(Player.all).to match_array outsiders
    end

    it "deletes nothing and confirms again when a confirmed record stopped matching and another started", :aggregate_failures do
      confirm_all_matching
      digest = hidden_value("confirmed_digest")
      smiths.first.update!(name: "Alice Elsewhere")
      newcomer = FactoryBot.create :player, name: "Dan Smithfield"

      expect { submit_confirmation }.not_to change(Player, :count)
      expect(response).to have_http_status(:unprocessable_content)
      expect(response.body).to include("3 Players will be deleted")
      expect(response.body).to include("The matching records changed")
      expect(hidden_value("confirmed_digest")).not_to eq digest

      submit_confirmation
      expect(flash[:success]).to eq "3 Players successfully deleted"
      expect(Player.all).to match_array outsiders + [smiths.first]
      expect(Player.where(id: newcomer.id)).not_to exist
    end

    it "deletes nothing and confirms the larger set when a matching record was added", :aggregate_failures do
      confirm_all_matching
      FactoryBot.create :player, name: "Dan Smithfield"

      expect { submit_confirmation }.not_to change(Player, :count)
      expect(response).to have_http_status(:unprocessable_content)
      expect(response.body).to include("4 Players will be deleted")
    end

    it "deletes nothing when the digest is missing or tampered with", :aggregate_failures do
      expect { delete(bulk_delete_path(model_name: "player", **flagged)) }.not_to change(Player, :count)
      expect(response).to have_http_status(:unprocessable_content)

      expect { delete(bulk_delete_path(model_name: "player", **flagged, confirmed_digest: "0" * 64)) }.not_to change(Player, :count)
      expect(response).to have_http_status(:unprocessable_content)
    end

    it "states the search query, each filter with its operator and value, and the scope tab" do
      smiths.first.update!(retired: true)
      RailsAdminNext.config(Player) { list { scopes [nil, :retired] } }
      confirm_all_matching(scope: "retired", f: {name: {"1" => {o: "like", v: "Smith"}}})

      expect(summary).to include("Search: Smithfield", "Name Contains Smith", "Scope: Retired")
    end

    it "labels the operators boolean and number filters post, not their raw tokens", :aggregate_failures do
      number = smiths.first.number.to_s
      confirm_all_matching(f: {retired: {"1" => {v: "_present"}}, injured: {"2" => {v: "false"}}, number: {"3" => {o: "default", v: [number, "", ""]}}})

      expect(summary).to include("Retired Is present", "Injured False", "Number #{number}")
      expect(summary).not_to include("_present", "Default")
    end

    it "states the default scope tab when the request names none" do
      smiths.first.update!(retired: true)
      RailsAdminNext.config(Player) { list { scopes [:retired, nil] } }
      confirm_all_matching

      expect(summary).to include("Scope: Retired")
    end

    it "says every record is selected when nothing narrows the list" do
      confirm_all_matching(query: "")
      expect(summary).to include("every Player")
    end

    it "renders a search query containing markup escaped", :aggregate_failures do
      FactoryBot.create :player, name: "<b>Bold</b>"
      confirm_all_matching(query: "<b>Bold</b>")

      expect(response.body).to include("Search: &lt;b&gt;Bold&lt;/b&gt;")
      expect(response.body).not_to include("Search: <b>Bold</b>")
    end

    it "carries data-turbo-confirm with the count sentence on its submit" do
      confirm_all_matching
      button = Nokogiri::HTML(response.body).at_css("form[action*='bulk_delete'] button[type=submit]:not([name])")
      expect(button["data-turbo-confirm"]).to start_with "3 Players will be deleted"
    end

    it "deletes nothing when the confirmation is cancelled", :aggregate_failures do
      confirm_all_matching
      expect { submit_confirmation(button: "_continue") }.not_to change(Player, :count)
      expect(flash[:notice]).to eq "No actions were taken"
    end

    it "redirects with the nothing-left notice when nothing matches", :aggregate_failures do
      confirm_all_matching(query: "Nobody")
      expect(response).to redirect_to(index_path(model_name: "player"))
      expect(flash[:notice]).to eq "Nothing was left to delete"
    end

    it "redirects with the nothing-left notice when every match is gone at submit", :aggregate_failures do
      confirm_all_matching
      Player.where(id: smiths.map(&:id)).delete_all

      submit_confirmation
      expect(response).to have_http_status(:redirect)
      expect(flash[:notice]).to eq "Nothing was left to delete"
      expect(flash[:error]).to be_nil
    end

    it "counts and deletes a record matched through two associated rows once", :aggregate_failures do
      RailsAdminNext.config Player do
        list do
          field :name
          field :comments do
            queryable true
            searchable :content
          end
        end
      end
      2.times { FactoryBot.create :comment, commentable: smiths.first, content: "zebra crossing" }

      confirm_all_matching(query: "zebra")
      expect(response.body).to include("1 Player will be deleted")

      submit_confirmation
      expect(flash[:success]).to eq "1 Player successfully deleted"
      expect(Player.count).to eq 4
    end

    it "audits each destroyed record" do
      RailsAdminNext.config do |config|
        config.audit_with :paper_trail
      end
      confirm_all_matching
      expect_any_instance_of(RailsAdminNext::Extensions::PaperTrail::AuditingAdapter).to receive(:delete_object).exactly(3).times

      submit_confirmation
    end
  end

  context "acting on every matching record of a model whose default_scope hides some", active_record: true do
    let!(:hidden) { Comment::Confirmed.unscoped.create!(content: "not confirmed") }
    let!(:confirmed) { FactoryBot.create(:comment_confirmed) }

    before { RailsAdminNext.config(Comment::Confirmed) { scope { Comment::Confirmed.unscoped } } }

    it "destroys the hidden records too" do
      post(bulk_action_path(bulk_action: "bulk_delete", model_name: "comment~confirmed", all_matching: "true"))
      expect(response.body).to include("2 Confirmeds will be deleted")

      submit_confirmation
      expect(Comment.where(id: [hidden.id, confirmed.id])).not_to exist
    end
  end

  context "acting on every matching record with composite primary keys", composite_primary_keys: true do
    let!(:fanships) { FactoryBot.create_list(:fanship, 3) }

    it "deletes exactly the matching rows", :aggregate_failures do
      keep = fanships.first
      RailsAdminNext.config(Fanship) { scope { Fanship.where.not(fan_id: keep.fan_id) } }
      post(bulk_action_path(bulk_action: "bulk_delete", model_name: "fanship", all_matching: "true"))

      submit_confirmation
      expect(flash[:success]).to eq "2 Fanships successfully deleted"
      expect(Fanship.all).to eq [keep]
    end
  end

  describe "deleting in the background" do
    let!(:players) { FactoryBot.create_list(:player, 4) }

    def threshold(value)
      RailsAdminNext.config do |config|
        config.actions do
          dashboard
          index
          bulk_delete { background_threshold value }
        end
      end
    end

    def confirm_and_submit(**params)
      post(bulk_action_path(bulk_action: "bulk_delete", model_name: "player", all_matching: "true", **params))
      submit_confirmation
    end

    it "deletes 500 records in the request by default" do
      expect(RailsAdminNext::Config::Actions.find(:bulk_delete).background_threshold).to eq 500
    end

    it "deletes a set at the threshold in the request and enqueues nothing", :aggregate_failures do
      threshold 4
      expect { confirm_and_submit }.not_to have_enqueued_job(RailsAdminNext::BulkDeleteJob)
      expect(Player.count).to eq 0
    end

    it "enqueues a set above the threshold and deletes nothing until the jobs run", :aggregate_failures do
      threshold 3
      expect { confirm_and_submit }.to have_enqueued_job(RailsAdminNext::BulkDeleteJob).exactly(1)
      expect(Player.count).to eq 4
      expect(response).to redirect_to(index_path(model_name: "player"))

      perform_enqueued_jobs
      expect(Player.count).to eq 0
    end

    it "hands a custom auditing adapter the submitting user from the job, with no request", :aggregate_failures do
      user = FactoryBot.create(:user)
      audited = []
      adapter = Struct.new(:context) do
        define_method(:delete_object) { |object, _model, deleted_by| audited << [object.id, deleted_by, context.respond_to?(:request)] }
      end
      RailsAdminNext.config do |config|
        config.current_user_method { user }
        config.audit_with { @auditing_adapter = adapter.new(self) }
        config.actions do
          dashboard
          index
          bulk_delete { background_threshold 3 }
        end
      end

      confirm_and_submit
      expect(audited).to be_empty
      perform_enqueued_jobs

      expect(audited).to match_array(players.map { [it.id, user, false] })
    end

    it "still deletes the slices of a user deleted before they run, leaving the audit unattributed", :aggregate_failures do
      user = FactoryBot.create(:user)
      audited = []
      adapter = Struct.new(:context) do
        define_method(:delete_object) { |object, _model, deleted_by| audited << [object.id, deleted_by] }
      end
      RailsAdminNext.config do |config|
        config.current_user_method { user }
        config.audit_with { @auditing_adapter = adapter.new(self) }
        config.actions do
          dashboard
          index
          bulk_delete { background_threshold 3 }
        end
      end

      confirm_and_submit
      user.destroy!
      perform_enqueued_jobs

      expect(Player.where(id: players.map(&:id))).to be_empty
      expect(audited).to match_array(players.map { [it.id, nil] })
    end

    it "redirects to the list the reader came from" do
      threshold 3
      post(bulk_action_path(bulk_action: "bulk_delete", model_name: "player", all_matching: "true", return_to: "/admin/player?query=x"))
      submit_confirmation
      expect(response).to redirect_to("/admin/player?query=x")
    end

    it "enqueues an explicit selection above the threshold too" do
      threshold 3
      post(bulk_action_path(bulk_action: "bulk_delete", model_name: "player", bulk_ids: players.map(&:id)))
      expect { submit_confirmation }.to have_enqueued_job(RailsAdminNext::BulkDeleteJob)
    end

    it "deletes a set of any size in the request with an infinite threshold" do
      threshold Float::INFINITY
      expect { confirm_and_submit }.not_to have_enqueued_job
      expect(Player.count).to eq 0
    end

    it "cuts a large key set into slices, every key in exactly one", :aggregate_failures do
      threshold 0
      stub_const("RailsAdminNext::BulkDeletion::SLICE_BYTES", 1)
      confirm_and_submit

      slices = enqueued_jobs.select { it["job_class"] == "RailsAdminNext::BulkDeleteJob" }.map { it["arguments"][1] }
      expect(slices.size).to eq 4
      expect(slices.flatten).to match_array players.map(&:id)
    end

    it "enqueues every confirmed key when no authorization adapter is configured" do
      threshold 0
      confirm_and_submit
      expect(enqueued_jobs.flat_map { it["arguments"][1] }).to match_array players.map(&:id)
    end

    it "reports a slice the queue refused as stopped rather than waiting on it", :aggregate_failures do
      threshold 0
      stub_const("RailsAdminNext::BulkDeletion::SLICE_BYTES", 1)
      allow(ActiveJob::Base.queue_adapter).to receive(:enqueue_all) do |jobs|
        jobs.drop(1).each { it.successfully_enqueued = true }
        jobs.size - 1
      end
      confirm_and_submit

      expect(RailsAdminNext::BulkDeletion::Progress.summary(session[:rails_admin_next_bulk_deletions].last).state).to eq :stopped
    end

    it "keeps the id in the session so the next page can show the progress" do
      threshold 0
      confirm_and_submit
      expect(session[:rails_admin_next_bulk_deletions].size).to eq 1
    end

    it "still enqueues and says the records are being deleted when the cache keeps nothing", :aggregate_failures do
      threshold 0
      allow(Rails).to receive(:cache).and_return(ActiveSupport::Cache::NullStore.new)
      confirm_and_submit

      expect(flash[:notice]).to eq "4 Players are being deleted in the background."
      expect(session[:rails_admin_next_bulk_deletions]).to be_nil
      perform_enqueued_jobs
      expect(Player.count).to eq 0
    end
  end

  describe "explicit selections" do
    let!(:players) { FactoryBot.create_list(:player, 3) }

    it "lists a small selection and carries its ids in hidden fields, not the URL", :aggregate_failures do
      post(bulk_action_path(bulk_action: "bulk_delete", model_name: "player", bulk_ids: players[0..1].map(&:id)))

      players[0..1].each { expect(response.body).to include(it.name) }
      action, fields = confirmation_fields
      expect(fields["bulk_ids"]).to match_array players[0..1].map { it.id.to_s }
      expect(action).not_to include("bulk_ids")
      expect(hidden_value("confirmed_digest")).to be_nil
    end

    it "states the count above the listing limit and deletes the selection", :aggregate_failures do
      stub_const("RailsAdminNext::Config::Actions::BulkDelete::LIST_LIMIT", 2)
      post(bulk_action_path(bulk_action: "bulk_delete", model_name: "player", bulk_ids: players.map(&:id)))

      expect(response.body).to include("3 Players will be deleted")
      players.each { expect(response.body).not_to include(it.name) }

      submit_confirmation
      expect(flash[:success]).to eq "3 Players successfully deleted"
      expect(Player.count).to eq 0
    end

    it "destroys nothing for an unflagged DELETE without ids, with or without all", :aggregate_failures do
      expect { delete(bulk_delete_path(model_name: "player")) }.not_to change(Player, :count)
      expect(flash[:notice]).to eq "Nothing was left to delete"

      expect { delete(bulk_delete_path(model_name: "player", all: "true")) }.not_to change(Player, :count)
      expect(flash[:notice]).to eq "Nothing was left to delete"
    end
  end

  context "with composite primary keys", composite_primary_keys: true do
    let!(:fanships) { FactoryBot.create_list(:fanship, 3) }

    it "provides check boxes for bulk operation" do
      visit index_path(model_name: "fanship")
      fanships.each { |fanship| is_expected.to have_css(%(input[name="bulk_ids[]"][value="#{RailsAdminNext::Support::CompositeKeysSerializer.serialize(fanship.id)}"])) }
    end

    it "deletes selected records" do
      delete(bulk_delete_path(bulk_action: "bulk_delete", model_name: "fanship", bulk_ids: fanships[0..1].map { |fanship| RailsAdminNext::Support::CompositeKeysSerializer.serialize(fanship.id) }))
      expect(flash[:success]).to match(/2 Fanships successfully deleted/)
      expect(Fanship.all).to eq fanships[2..2]
    end
  end
end
