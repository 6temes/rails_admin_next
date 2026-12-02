# frozen_string_literal: true

module RailsAdminNext
  module MainHelper
    FILTER_OPERATOR_LABELS = {
      "_blank" => "is_blank", "_not_null" => "is_present", "_null" => "is_blank", "_present" => "is_present",
      "ends_with" => "ends_with", "false" => "false", "is" => "is_exactly", "last_week" => "last_week", "like" => "contains",
      "not_like" => "does_not_contain", "starts_with" => "starts_with", "this_week" => "this_week",
      "today" => "today", "true" => "true", "yesterday" => "yesterday"
    }.freeze

    def rails_admin_form_for(*args, &)
      options = args.extract_options!.reverse_merge(builder: RailsAdminNext::FormBuilder)
      (options[:html] ||= {})[:novalidate] ||= !RailsAdminNext::Config.browser_validations
      html_data = (options[:html][:data] ||= {})
      html_data[:controller] = [html_data[:controller], "feedback"].compact.join(" ")
      html_data[:action] = [html_data[:action], "turbo:submit-start->feedback#start turbo:submit-end->feedback#end"].compact.join(" ")

      form_for(*(args << options), &)
    end

    def get_indicator(percent)
      return "" if percent < 0          # none
      return "info" if percent < 34     # < 1/100 of max
      return "success" if percent < 67  # < 1/10 of max
      return "warning" if percent < 84  # < 1/3 of max

      "danger"                          # > 1/3 of max
    end

    # The query string alone: a list rendered by a form submission must not carry the form's
    # fields into the URLs it builds, which the next-batch frame requests on its own.
    def list_params
      @_list_params ||= request.query_parameters.except("utf8", "bulk_export").with_indifferent_access.tap do |list_params|
        list_params.delete(:query) if list_params[:query].blank?
        list_params.delete(:sort_reverse) unless list_params[:sort_reverse] == "true"
        list_params.delete(:sort) if list_params[:sort] == @model_config.list.sort_by.to_s
      end
    end

    def list_batch_url(page)
      index_path(list_params.except(:page).merge(page:))
    end

    # From request.params, not list_params: a bulk confirmation receives the filter in the posted body.
    def list_filter_hidden_fields
      hidden_fields_for request.params.slice("query", "f", "sort", "sort_reverse")
    end

    # A GET form drops its action's query string, so params it must keep ride along as hidden fields.
    def hidden_fields_for(params)
      safe_join(URI.decode_www_form(params.to_query).map { |name, value| hidden_field_tag name, value, id: nil })
    end

    def scope_label(scope)
      I18n.t("admin.scopes.#{@abstract_model.to_param}.#{scope}", default: I18n.t("admin.scopes.#{scope}", default: scope.to_s.titleize))
    end

    # What selects an all-matching bulk delete: the search query, each filter as field, operator
    # and value, and the scope tab, or the whole model when nothing narrows the list.
    def bulk_delete_filter_summary
      items = []
      items << t("admin.form.bulk_delete_query", query: params[:query]) if params[:query].present?
      (filters_from_params || {}).each do |name, filters|
        label = filterable_fields.find { it.name.to_s == name }.label
        filters.each_value do |filter|
          next if filter["disabled"].present? || filter["o"] == "_discard"

          operator, values = filter["o"], Array(filter["v"]).compact_blank
          # Boolean and enum filters post their operator token as the value, as the statement builder reads it.
          operator, values = values.first, [] if operator.blank? && values.one? && FILTER_OPERATOR_LABELS.key?(values.first)
          operator_label = operator.presence && operator != "default" && t("admin.js.#{FILTER_OPERATOR_LABELS.fetch(operator, operator)}", default: operator.humanize)
          items << [label, operator_label, values.join(" – ")].compact_blank.join(" ")
        end
      end
      # The scope the list applied, which is the first tab when the request names none.
      items << t("admin.form.bulk_delete_scope", tab: scope_label(list_scope)) if list_scope
      return tag.p(t("admin.form.bulk_delete_everything", model_label: @model_config.label)) if items.empty?

      tag.p(t("admin.form.bulk_delete_matching", model_label_plural: @model_config.label_plural)) + tag.ul(safe_join(items.map { tag.li(it) }))
    end

    # Built from the request path rather than url_for, which reads routing options such as
    # script_name out of a symbolized query hash.
    def history_batch_url(page)
      "#{request.path}?#{request.query_parameters.except("page").merge("page" => page).to_query}"
    end

    def list_properties
      @_list_properties ||= @model_config.list.with(controller:, view: self, object: @abstract_model.model.new).fields_for_table
    end

    def filterable_fields
      @filterable_fields ||= @model_config.list.fields.select(&:filterable?)
    end

    def ordered_filters
      return @ordered_filters if @ordered_filters.present?

      @index = 0
      @ordered_filters = (filters_from_params || @model_config.list.filters).each_with_object({}) do |filter, memo|
        field_name = filter.is_a?(Array) ? filter.first : filter
        (filter.is_a?(Array) ? filter.last : {(@index += 1) => {"v" => ""}}).each do |index, filter_hash|
          if filter_hash["disabled"].blank?
            memo[index] = {field_name => filter_hash}
          else
            params[:f].delete(field_name)
          end
        end
      end.to_a.sort_by(&:first)
    end

    # Only the field => index => filter shape the filter box submits, for fields that
    # are filterable; hand-written or stale params are dropped rather than raising.
    def filters_from_params
      return unless params[:f].respond_to?(:permit!)

      names = filterable_fields.map { it.name.to_s }
      params[:f].permit!.to_h.filter_map do |name, filters_dump|
        [name, filters_dump.select { |_index, filter| filter.is_a?(Hash) }] if names.include?(name) && filters_dump.is_a?(Hash)
      end.to_h
    end

    def ordered_filter_options
      if ordered_filters
        @ordered_filter_options ||= ordered_filters.map do |duplet|
          filter_for_field = duplet[1]
          filter_name = filter_for_field.keys.first
          filter_hash = filter_for_field.values.first
          unless (field = filterable_fields.find { |f| f.name == filter_name.to_sym }&.with({view: self}))
            raise "#{filter_name} is not currently filterable; filterable fields are #{filterable_fields.map(&:name).join(", ")}"
          end

          field.filter_options.merge(
            index: duplet[0],
            operator: filter_hash["o"] || field.default_filter_operator,
            value: filter_hash["v"]
          )
        end
      end
    end
  end
end
