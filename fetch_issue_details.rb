#!/usr/bin/env ruby

# Script to fetch detailed information about a specific Sentry issue
# Usage: ./script/fetch_issue_details.rb ISSUE_ID [options]

require 'optparse'
require 'fileutils'
require 'json'
require_relative 'sentry_client'

def display_issue(issue)
  puts "=" * 80
  puts "ISSUE: #{issue['title']}"
  puts "=" * 80
  puts "ID: #{issue['id']}"
  puts "Culprit: #{issue['culprit']}" if issue['culprit']
  puts "Count: #{issue['count']} events"
  puts ""
end

def display_summary(issue_id, events)
  puts "=" * 80
  puts "SUMMARY"
  puts "=" * 80
  puts "Issue ID: #{issue_id}"
  puts "Events fetched: #{events.length}"
  puts ""
end

def display_events(events)
  events.each_with_index do |event, idx|
    puts "=" * 80
    puts "EVENT #{idx + 1}/#{events.length}: #{event['id']}"
    puts "=" * 80
    puts ""

    # Exception info - show first since it's most important
    if event['entries']
      event['entries'].each do |entry|
        case entry['type']
        when 'exception'
          display_exception(entry['data'])
        when 'request'
          display_request(entry['data'])
        end
      end
    end

    puts ""
  end
end

def display_exception(data)
  return unless data && data['values']

  puts "Stack Trace (app frames only):"
  puts ""

  data['values'].each do |exc|
    puts "Exception: #{exc['type']}: #{exc['value']}"
    puts ""

    if exc['stacktrace'] && exc['stacktrace']['frames']
      frames = exc['stacktrace']['frames']

      # Filter to only app frames
      app_frames = frames.select { |f| f['inApp'] }

      # If no app frames, show last 5 frames
      if app_frames.empty?
        app_frames = frames.last(5)
        puts "(No in-app frames found, showing last 5 frames)"
        puts ""
      end

      app_frames.each do |frame|
        in_app = frame['inApp'] ? '[APP]' : '[LIB]'
        filename = frame['filename'] || frame['absPath'] || '?'
        lineno = frame['lineNo'] || '?'
        function = frame['function'] || '?'

        puts "  #{in_app} #{filename}:#{lineno} in '#{function}'"

        # Show code context if available
        if frame['preContext'] && frame['preContext'].length > 0
          frame['preContext'].last(2).each do |line|
            puts "      | #{line}"
          end
        end

        if frame['contextLine']
          puts "      > #{frame['contextLine']}"
        end

        if frame['postContext'] && frame['postContext'].length > 0
          frame['postContext'].first(2).each do |line|
            puts "      | #{line}"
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
    puts "Request: #{method} #{url}"
    puts ""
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

# Parse command line options
options = {
  base_url: ENV['SENTRY_URL'] || 'https://sentry.io',
  auth_token: ENV['SENTRY_AUTH_TOKEN'],
  organization: ENV['SENTRY_ORG'],
  project: ENV['SENTRY_PROJECT'],
  ssl_verify: ENV['SENTRY_SSL_VERIFY'] != 'false',
  num_events: 1,
  output_file: nil
}

OptionParser.new do |opts|
  opts.banner = "Usage: fetch_issue_details.rb ISSUE_ID [options]"

  opts.on('-n', '--num-events N', Integer, 'Number of events to fetch (default: 1)') do |v|
    options[:num_events] = v
  end

  opts.on('-o', '--output FILE', 'Save JSON output to file (default: data/issue_<ID>.json)') do |v|
    options[:output_file] = v
  end

  opts.on('-u', '--url URL', 'Sentry base URL') do |v|
    options[:base_url] = v
  end

  opts.on('-t', '--token TOKEN', 'Sentry auth token') do |v|
    options[:auth_token] = v
  end

  opts.on('--[no-]ssl-verify', 'Verify SSL certificates') do |v|
    options[:ssl_verify] = v
  end

  opts.on('-h', '--help', 'Prints this help') do
    puts opts
    puts "\nExamples:"
    puts "  ./script/fetch_issue_details.rb 11"
    puts "  ./script/fetch_issue_details.rb TENDER-8"
    puts "  ./script/fetch_issue_details.rb 36 --num-events 10"
    puts "  ./script/fetch_issue_details.rb 11 --output issue_11.json"
    exit
  end
end.parse!

# Get issue ID from arguments
if ARGV.length < 1
  puts "Error: Issue ID required"
  puts "Usage: fetch_issue_details.rb ISSUE_ID [options]"
  puts "Run with -h for help"
  exit 1
end

issue_id = ARGV[0]

# Validate required options
missing = []
missing << 'auth_token' unless options[:auth_token]
missing << 'organization' unless options[:organization]
missing << 'project' unless options[:project]

unless missing.empty?
  puts "Error: Missing required configuration: #{missing.join(', ')}"
  puts "Set these in .env.sentry or via command line options"
  exit 1
end

# Fetch issue details
client = SentryClient.new(
  base_url: options[:base_url],
  auth_token: options[:auth_token],
  organization: options[:organization],
  project: options[:project],
  ssl_verify: options[:ssl_verify]
)

puts "Fetching issue #{issue_id}..."
puts ""

# Fetch issue metadata
puts "→ Fetching issue metadata..."
issue = client.fetch_issue(issue_id)

unless issue
  puts "Error: Could not fetch issue"
  exit 1
end

# Display issue summary
display_issue(issue)

# Fetch recent events
puts "→ Fetching #{options[:num_events]} recent event(s)..."
events = client.fetch_events(issue_id, limit: options[:num_events], max_details: 2)

# Display events with details
display_events(events)

# Display summary
display_summary(issue_id, events)

result = { issue: issue, events: events }

# Save to file (default to data directory)
if result
  if options[:output_file]
    output_path = options[:output_file]
  else
    # Default to data directory
    data_dir = File.join(__dir__, 'data')
    FileUtils.mkdir_p(data_dir) unless File.directory?(data_dir)
    output_path = File.join(data_dir, "issue_#{issue_id}.json")
  end

  File.write(output_path, JSON.pretty_generate(result))
  puts "\nSaved to: #{output_path}"
end
