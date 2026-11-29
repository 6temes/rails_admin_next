# frozen_string_literal: true

module ListBatchHelpers
  # Requests one batch as its next-batch frame does, and parses the frame it answers with.
  def fetch_batch(url, page_number)
    get url, headers: {"Turbo-Frame" => "list_batch_#{page_number}"}
    Capybara.string(Nokogiri::HTML5.fragment(response.body))
  end

  def batch_rows(body) = body.native.css("turbo-stream > template tr")

  def link_target(url)
    uri = URI(url)
    [uri.path, Rack::Utils.parse_nested_query(uri.query)]
  end

  def count_queries(&)
    counts = []
    counter = ->(*, payload) { counts << payload[:sql] if payload[:sql].match?(/\bCOUNT\(/i) }
    ActiveSupport::Notifications.subscribed(counter, "sql.active_record", &)
    counts
  end
end

RSpec.configure { it.include ListBatchHelpers, type: :request }
