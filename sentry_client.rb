# Shared Sentry API client
# Provides common functionality for fetching issues and events from Sentry

require 'net/http'
require 'net/https'
require 'openssl'
require 'json'
require 'uri'

class SentryClient
  def initialize(base_url:, auth_token:, organization:, project:, ssl_verify: true)
    @base_url = base_url.chomp('/')
    @auth_token = auth_token
    @organization = organization
    @project = project
    @ssl_verify = ssl_verify
  end

  # Make an authenticated HTTP request to the Sentry API
  def make_request(path)
    uri = URI.parse("#{@base_url}#{path}")

    request = Net::HTTP::Get.new(uri)
    request['Authorization'] = "Bearer #{@auth_token}"
    request['Content-Type'] = 'application/json'

    http = Net::HTTP.new(uri.hostname, uri.port)
    http.use_ssl = (uri.scheme == 'https')
    http.verify_mode = OpenSSL::SSL::VERIFY_NONE unless @ssl_verify

    http.request(request)
  end

  # Fetch a list of issues from a project
  # Returns array of issue objects or empty array on error
  def fetch_issues(limit: 25, query: nil, status: 'unresolved')
    params = {
      limit: limit,
      statsPeriod: '14d'
    }
    params[:query] = "is:#{status}" if status
    params[:query] = "#{params[:query]} #{query}" if query

    query_string = params.map { |k, v| "#{k}=#{URI.encode_www_form_component(v.to_s)}" }.join('&')
    path = "/api/0/projects/#{@organization}/#{@project}/issues/?#{query_string}"

    response = make_request(path)

    if response.code.to_i != 200
      return []
    end

    JSON.parse(response.body)
  end

  # Fetch metadata for a specific issue
  # Returns issue object or nil on error
  def fetch_issue(issue_id)
    path = "/api/0/issues/#{issue_id}/"
    response = make_request(path)

    if response.code.to_i != 200
      return nil
    end

    JSON.parse(response.body)
  end

  # Fetch events for an issue
  # Returns array of event objects with full details
  def fetch_events(issue_id, limit: 1, max_details: 2)
    path = "/api/0/issues/#{issue_id}/events/?limit=#{limit}"
    response = make_request(path)

    if response.code.to_i != 200
      return []
    end

    event_summaries = JSON.parse(response.body)

    # Fetch full details for each event (limit to max_details)
    event_summaries.first(max_details).map do |summary|
      fetch_event_details(summary['id'])
    end.compact
  end

  # Fetch full details for a specific event
  # Returns event object or nil on error
  def fetch_event_details(event_id)
    path = "/api/0/projects/#{@organization}/#{@project}/events/#{event_id}/"
    response = make_request(path)

    if response.code.to_i != 200
      return nil
    end

    JSON.parse(response.body)
  end
end
