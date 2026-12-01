# frozen_string_literal: true

require "spec_helper"

RSpec.describe RailsAdminNext::BulkDeletionsController, type: :controller do
  routes { RailsAdminNext::Engine.routes }

  before do
    RailsAdminNext.config do |c|
      c.authenticate_with { warden.authenticate! scope: :user }
      c.current_user_method(&:current_user)
    end
    login_as FactoryBot.create(:user, roles: [:admin])
  end

  context "under a host parent controller that verifies Pundit authorization" do
    controller(described_class) do
      include defined?(::Pundit::Authorization) ? ::Pundit::Authorization : ::Pundit

      after_action :verify_authorized
      after_action :verify_policy_scoped
    end

    it "answers a poll" do
      RailsAdminNext.config { |c| c.authorize_with(:pundit) }
      get :show, params: {id: "abc"}
      expect(response).to have_http_status(:ok)
    end
  end

  context "under a host parent controller that verifies ActionPolicy authorization" do
    controller(described_class) do
      after_action { ::ActionPolicy::Controller.instance_method(:verify_authorized_scoped).bind_call(self) }
      after_action { ::ActionPolicy::Controller.instance_method(:verify_authorized).bind_call(self) }
    end

    it "answers a poll" do
      RailsAdminNext.config { |c| c.authorize_with(:action_policy) }
      get :show, params: {id: "abc"}
      expect(response).to have_http_status(:ok)
    end
  end
end
