#!/usr/bin/env ruby
# frozen_string_literal: true

# Sentry TUI - Interactive terminal interface for browsing Sentry issues
# Usage: cd script/sentry_tools && bundle install && bundle exec ruby tui.rb

require 'bundler/setup'
require 'tty-prompt'
require 'tty-table'
require 'tty-box'
require 'tty-screen'
require 'pastel'
require 'json'
require 'fileutils'
require_relative 'sentry_client'

class SentryTUI
  def initialize(base_url:, auth_token:, organization:, project:, ssl_verify: true)
    @client = SentryClient.new(
      base_url: base_url,
      auth_token: auth_token,
      organization: organization,
      project: project,
      ssl_verify: ssl_verify
    )
    @organization = organization
    @project = project

    @prompt = TTY::Prompt.new
    @pastel = Pastel.new
    @screen_width = TTY::Screen.width
  end

  def run
    loop do
      clear_screen
      print_header

      choice = @prompt.select("What would you like to do?", filter: true) do |menu|
        menu.choice "List unresolved issues", :list_unresolved
        menu.choice "List resolved issues", :list_resolved
        menu.choice "Search issues", :search
        menu.choice "Exit", :exit
      end

      case choice
      when :list_unresolved
        list_issues(status: 'unresolved')
      when :list_resolved
        list_issues(status: 'resolved')
      when :search
        search_issues
      when :exit
        puts @pastel.green("\nGoodbye!")
        break
      end
    end
  end

  private

  def clear_screen
    print "\e[2J\e[H"
  end

  def print_header
    box = TTY::Box.frame(
      width: @screen_width > 80 ? 80 : @screen_width - 4,
      border: :thick,
      align: :center,
      padding: 1,
      title: { top_left: " SENTRY ISSUE BROWSER " }
    ) do
      "#{@pastel.cyan.bold('Organization:')} #{@organization}\n" +
      "#{@pastel.cyan.bold('Project:')} #{@project}"
    end
    puts box
    puts ""
  end


  def list_issues(status: 'unresolved')
    clear_screen
    print_header

    puts @pastel.yellow("Fetching #{status} issues...")
    issues = @client.fetch_issues(status: status, limit: 50)

    if issues.empty?
      @prompt.warn("No #{status} issues found!")
      @prompt.keypress("Press any key to continue...")
      return
    end

    clear_screen
    print_header

    # Create table
    table = TTY::Table.new(
      header: ['#', 'Count', 'Title', 'Culprit'],
      rows: issues.first(25).map.with_index do |issue, idx|
        [
          @pastel.cyan((idx + 1).to_s),
          @pastel.yellow(issue['count'].to_s),
          truncate(issue['title'], 40),
          truncate(issue['culprit'] || 'N/A', 30)
        ]
      end
    )

    puts table.render(:unicode, padding: [0, 1], width: @screen_width - 4)
    puts ""

    choices = issues.first(25).map.with_index do |issue, idx|
      {
        name: "#{idx + 1}. [#{issue['count']}x] #{truncate(issue['title'], 60)}",
        value: issue['id']
      }
    end
    choices << { name: @pastel.dim('← Back to main menu'), value: :back }

    selected = @prompt.select("Select an issue to view details:",
                              choices,
                              filter: true,
                              per_page: 15)

    return if selected == :back

    view_issue_details(selected)
  end

  def search_issues
    clear_screen
    print_header

    query = @prompt.ask("Enter search query or issue ID:", required: true)

    # If query is just a number, treat it as an issue ID
    if query =~ /^\d+$/
      view_issue_details(query)
      return
    end

    puts @pastel.yellow("\nSearching...")
    issues = @client.fetch_issues(query: query, limit: 50)

    if issues.empty?
      @prompt.warn("No issues found matching '#{query}'")
      @prompt.keypress("Press any key to continue...")
      return
    end

    clear_screen
    print_header
    puts @pastel.green("Found #{issues.length} issues matching '#{query}'")
    puts ""

    choices = issues.first(25).map.with_index do |issue, idx|
      {
        name: "#{idx + 1}. [#{issue['count']}x] #{truncate(issue['title'], 60)}",
        value: issue['id']
      }
    end
    choices << { name: @pastel.dim('← Back to main menu'), value: :back }

    selected = @prompt.select("Select an issue:", choices, filter: true, per_page: 15)

    return if selected == :back

    view_issue_details(selected)
  end

  def view_issue_details(issue_id)
    clear_screen
    print_header

    puts @pastel.yellow("→ Fetching issue metadata...")

    # Fetch issue metadata
    issue = @client.fetch_issue(issue_id)
    unless issue
      @prompt.error("Error fetching issue")
      @prompt.keypress("Press any key to continue...")
      return
    end

    puts @pastel.yellow("→ Fetching recent event...")

    # Fetch recent events
    events = @client.fetch_events(issue_id, limit: 1, max_details: 1)

    clear_screen
    print_header

    # Display issue info
    box = TTY::Box.frame(
      width: @screen_width > 100 ? 100 : @screen_width - 4,
      border: :thick,
      padding: 1,
      title: { top_left: " ISSUE DETAILS " }
    ) do
      "#{@pastel.red.bold('Error:')} #{issue['title']}\n\n" +
      "#{@pastel.cyan('ID:')} #{issue['id']} | " +
      "#{@pastel.cyan('Short ID:')} #{issue['shortId']}\n" +
      "#{@pastel.cyan('Culprit:')} #{issue['culprit'] || 'N/A'}\n" +
      "#{@pastel.cyan('Count:')} #{issue['count']} events | " +
      "#{@pastel.cyan('Users:')} #{issue['userCount']}\n" +
      "#{@pastel.cyan('First seen:')} #{issue['firstSeen']}\n" +
      "#{@pastel.cyan('Last seen:')} #{issue['lastSeen']}\n" +
      "#{@pastel.cyan('Status:')} #{format_status(issue['status'])}"
    end
    puts box
    puts ""

    if events.empty?
      @prompt.warn("No events found for this issue")
    else
      display_event_details(events.first)
    end

    puts ""

    loop do
      choice = @prompt.select("What next?") do |menu|
        menu.choice "Save event details to file", :save_file
        menu.choice "← Back to issue list", :back
      end

      case choice
      when :save_file
        data_dir = File.join(__dir__, 'data')
        default_filename = File.join(data_dir, "issue_#{issue_id}.json")
        filename = @prompt.ask("Enter filename:", default: default_filename)

        # Ensure directory exists
        FileUtils.mkdir_p(File.dirname(filename))

        File.write(filename, JSON.pretty_generate({ issue: issue, events: events }))
        @prompt.ok("Saved to #{filename}")
        @prompt.keypress("Press any key to continue...")
        # Loop back to menu without re-fetching
      when :back
        return
      end
    end
  end


  def display_event_details(event)
    return unless event && event['entries']

    event['entries'].each do |entry|
      case entry['type']
      when 'exception'
        display_exception(entry['data'])
      when 'request'
        display_request(entry['data'])
      end
    end
  end

  def display_exception(data)
    return unless data && data['values']

    puts @pastel.yellow.bold("Stack Trace (app frames only):")
    puts ""

    data['values'].each do |exc|
      puts @pastel.red("#{exc['type']}: #{exc['value']}")
      puts ""

      if exc['stacktrace'] && exc['stacktrace']['frames']
        frames = exc['stacktrace']['frames']
        app_frames = frames.select { |f| f['inApp'] }

        if app_frames.empty?
          app_frames = frames.last(5)
          puts @pastel.dim("(No in-app frames found, showing last 5 frames)")
          puts ""
        end

        app_frames.each do |frame|
          in_app = frame['inApp'] ? @pastel.green('[APP]') : @pastel.dim('[LIB]')
          filename = frame['filename'] || frame['absPath'] || '?'
          lineno = frame['lineNo'] || '?'
          function = frame['function'] || '?'

          puts "  #{in_app} #{@pastel.cyan(filename)}:#{@pastel.yellow(lineno)} in '#{@pastel.magenta(function)}'"

          # Show code context
          if frame['contextLine']
            if frame['preContext'] && frame['preContext'].length > 0
              frame['preContext'].last(2).each do |line|
                puts @pastel.dim("      | #{line}")
              end
            end

            puts @pastel.bright_white("      > #{frame['contextLine']}")

            if frame['postContext'] && frame['postContext'].length > 0
              frame['postContext'].first(2).each do |line|
                puts @pastel.dim("      | #{line}")
              end
            end
          end

          puts ""
        end
      end
    end
  end

  def display_request(data)
    return unless data

    method = data['method'] || 'GET'
    url = data['url']

    if url
      puts @pastel.cyan("Request: #{method} #{url}")
      puts ""
    end
  end

  def format_status(status)
    case status
    when 'unresolved'
      @pastel.red.bold(status)
    when 'resolved'
      @pastel.green.bold(status)
    else
      @pastel.yellow(status)
    end
  end

  def truncate(text, length)
    return text if text.length <= length
    "#{text[0...length-3]}..."
  end
end

# Load configuration from .env.sentry
env_file = File.join(__dir__, '.env.sentry')

unless File.exist?(env_file)
  puts "Error: .env.sentry not found at #{env_file}"
  puts "Please create .env.sentry in this directory with your Sentry configuration"
  exit 1
end

# Source the .env.sentry file
File.readlines(env_file).each do |line|
  next if line.strip.empty? || line.start_with?('#')

  if line =~ /^export\s+([^=]+)=(.+)$/
    key, value = $1, $2
    value = value.strip.gsub(/^['"]|['"]$/, '')
    ENV[key] = value
  end
end

# Validate required configuration
required = %w[SENTRY_URL SENTRY_AUTH_TOKEN SENTRY_ORG SENTRY_PROJECT]
missing = required.select { |key| ENV[key].nil? || ENV[key].empty? }

unless missing.empty?
  puts "Error: Missing required configuration: #{missing.join(', ')}"
  puts "Please set these in .env.sentry"
  exit 1
end

# Run the TUI
tui = SentryTUI.new(
  base_url: ENV['SENTRY_URL'],
  auth_token: ENV['SENTRY_AUTH_TOKEN'],
  organization: ENV['SENTRY_ORG'],
  project: ENV['SENTRY_PROJECT'],
  ssl_verify: ENV['SENTRY_SSL_VERIFY'] != 'false'
)

begin
  tui.run
rescue Interrupt
  puts "\n\nInterrupted. Goodbye!"
  exit 0
end
