# frozen_string_literal: true

RailsAdminNext::Engine.routes.draw do
  # Before the :model_name scope, which would otherwise read the path as a model's show page.
  resources :bulk_deletions, only: :show
  controller "main" do
    RailsAdminNext::Config::Actions.all(:root).each { |action| match "/#{action.route_fragment}", action: action.action_name, as: action.action_name, via: action.http_methods }
    scope ":model_name" do
      RailsAdminNext::Config::Actions.all(:collection).each { |action| match "/#{action.route_fragment}", action: action.action_name, as: action.action_name, via: action.http_methods }
      post "/bulk_action", action: :bulk_action, as: "bulk_action"
      scope ":id" do
        RailsAdminNext::Config::Actions.all(:member).each { |action| match "/#{action.route_fragment}", action: action.action_name, as: action.action_name, via: action.http_methods }
      end
    end
  end
end
