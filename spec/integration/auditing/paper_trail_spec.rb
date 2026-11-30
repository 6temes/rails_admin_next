# frozen_string_literal: true

require "spec_helper"

RSpec.describe "RailsAdminNext PaperTrail auditing", active_record: true do
  before(:each) do
    RailsAdminNext.config do |config|
      config.audit_with :paper_trail
    end
  end

  shared_examples :paper_on_object_creation do
    describe "on object creation", type: :request do
      subject { page }
      before do
        @user = FactoryBot.create :user
        RailsAdminNext::Config.authenticate_with { warden.authenticate! scope: :user }
        RailsAdminNext::Config.current_user_method(&:current_user)
        login_as @user
        with_versioning do
          visit new_path(model_name: paper_model_name)
          fill_in paper_field_name, with: "Jackie Robinson"
          click_button "Save"
          @object = RailsAdminNext::AbstractModel.new(paper_class_name).first
        end
      end

      it "records a version" do
        expect(@object.versions.size).to eq 1
        expect(@object.versions.first.whodunnit).to eq @user.id.to_s
      end
    end
  end

  shared_examples :paper_history do
    describe "model history fetch" do
      before(:each) do
        PaperTrail::Version.delete_all
        @model = RailsAdminNext::AbstractModel.new(paper_class_name)
        @user = FactoryBot.create :user
        @paper_trail_test = FactoryBot.create(paper_factory)
        with_versioning do
          # `PaperTrail.whodunnit` deprecated in PT 9, will be removed in 10.
          # Use `PaperTrail.request.whodunnit` instead.
          if PaperTrail.respond_to?(:request)
            PaperTrail.request.whodunnit = @user.id
          else
            PaperTrail.whodunnit = @user.id
          end
          30.times do |i|
            @paper_trail_test.update!(name: "updated name #{i}")
          end
        end
      end

      it "creates versions" do
        expect(paper_class_name.constantize.version_class_name.constantize.count).to eq(30)
      end

      describe "model history fetch with auditing adapter" do
        before(:all) do
          @adapter = RailsAdminNext::Extensions::PaperTrail::AuditingAdapter.new(nil)
        end

        it "fetches on page of history" do
          versions = @adapter.listing_for_model @model, nil, false, false, false, nil, 20
          expect(versions.total_count).to eq(30)
          expect(versions.count).to eq(20)
        end

        it "derives total_pages from total_count without walking GearedPagination#page_count" do
          expect_any_instance_of(GearedPagination::Recordset).not_to receive(:page_count)
          versions = @adapter.listing_for_model @model, nil, false, false, false, nil, 20
          expect(versions.total_pages).to eq(2)
        end

        it "respects RailsAdminNext::Config.default_items_per_page" do
          RailsAdminNext.config.default_items_per_page = 15
          versions = @adapter.listing_for_model @model, nil, false, false, false, nil
          expect(versions.total_count).to eq(30)
          expect(versions.count).to eq(15)
        end

        it "sets correct next page" do
          versions = @adapter.listing_for_model @model, nil, false, false, false, 2, 10
          expect(versions.next_page).to eq(3)
        end

        it "can fetch all history" do
          versions = @adapter.listing_for_model @model, nil, false, false, true, nil, 20
          expect(versions.total_count).to eq(30)
          expect(versions.count).to eq(30)
        end

        describe "returned version objects" do
          before(:each) do
            @padinated_listing = @adapter.listing_for_model @model, nil, false, false, false, nil
            @version = @padinated_listing.first
          end

          it "#username returns user email" do
            expect(@version.username).to eq(@user.email)
          end

          it "#message returns event" do
            expect(@version.message).to eq("update")
          end

          describe "changed item attributes" do
            it "#item returns item.id" do
              expect(@version.item).to eq(@paper_trail_test.id)
            end

            it "#table returns item class name" do
              expect(@version.table.to_s).to eq(@model.model.base_class.name)
            end
          end

          it "sorts an object history by the requested column" do
            versions = @paper_trail_test.public_send(@model.model.versions_association_name)
            versions.each_with_index { |version, i| version.update_columns(whodunnit: format("user %02d", 29 - i)) }

            history = @adapter.listing_for_object @model, @paper_trail_test, nil, "username", false, true, nil
            expect(history.map(&:username)).to eq versions.map(&:whodunnit).sort
          end

          it "lists an object history newest first by default" do
            versions = @paper_trail_test.public_send(@model.model.versions_association_name).reorder(:id)
            versions.each_with_index { |version, i| version.update_columns(whodunnit: format("user %02d", i)) }

            history = @adapter.listing_for_object @model, @paper_trail_test, nil, nil, false, true, nil
            expect(history.map(&:username)).to eq versions.map(&:whodunnit).reverse
          end

          it "paginates an object history page", :aggregate_failures do
            versions = @adapter.listing_for_object @model, @paper_trail_test, nil, false, false, false, 2, 10
            expect(versions.total_count).to eq(30)
            expect(versions.count).to eq(10)
            expect(versions.current_page).to eq(2)
          end
        end
      end
    end
  end

  describe "a background bulk delete", type: :request do
    it "attributes each destroy version to the submitting user" do
      user = FactoryBot.create :user
      RailsAdminNext.config do |c|
        c.authenticate_with { warden.authenticate! scope: :user }
        c.current_user_method(&:current_user)
        c.actions do
          dashboard
          index
          bulk_delete { background_threshold 0 }
        end
      end
      login_as user
      records = FactoryBot.create_list(:paper_trail_test, 2)

      with_versioning do
        delete bulk_delete_path(model_name: "paper_trail_test", bulk_ids: records.map(&:id))
        perform_enqueued_jobs
      end

      expect(PaperTrail::Version.where(item_type: "PaperTrailTest", event: "destroy").pluck(:whodunnit)).to eq [user.id.to_s] * 2
    end
  end

  context "with a normal PaperTrail model" do
    let(:paper_class_name) { "PaperTrailTest" }
    let(:paper_factory) { :paper_trail_test }

    it_behaves_like :paper_on_object_creation do
      let(:paper_model_name) { "paper_trail_test" }
      let(:paper_field_name) { "paper_trail_test[name]" }
    end

    it_behaves_like :paper_history
  end

  context "with a subclassed PaperTrail model" do
    let(:paper_class_name) { "PaperTrailTestSubclass" }
    let(:paper_factory) { :paper_trail_test_subclass }

    it_behaves_like :paper_on_object_creation do
      let(:paper_model_name) { "paper_trail_test_subclass" }
      let(:paper_field_name) { "paper_trail_test_subclass[name]" }
    end

    it_behaves_like :paper_history
  end

  context "with a namespaced PaperTrail model" do
    let(:paper_class_name) { "PaperTrailTest::SubclassInNamespace" }
    let(:paper_factory) { :paper_trail_test_subclass_in_namespace }

    it_behaves_like :paper_on_object_creation do
      let(:paper_model_name) { "paper_trail_test~subclass_in_namespace" }
      let(:paper_field_name) { "paper_trail_test_subclass_in_namespace[name]" }
    end

    it_behaves_like :paper_history
  end

  context "with a PaperTrail model with custom version association name" do
    let(:paper_class_name) { "PaperTrailTestWithCustomAssociation" }
    let(:paper_factory) { :paper_trail_test_with_custom_association }

    it_behaves_like :paper_history
  end
end
