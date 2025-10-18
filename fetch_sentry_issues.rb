#!/usr/bin/env ruby

# Script to fetch issues from Sentry for creating test cases
# Usage: ./script/fetch_sentry_issues.rb [options]

require 'optparse'
require_relative 'sentry_client'

def display_issues(issues)
  if issues.empty?
    puts "No issues found."
    return
  end

  puts "Found #{issues.length} issues:\n\n"

  issues.each_with_index do |issue, idx|
    puts "#{idx + 1}. #{issue['title']}"
    puts "   ID: #{issue['id']}"
    puts "   Short ID: #{issue['shortId']}"
    puts "   Status: #{issue['status']}"
    puts "   Level: #{issue['level']}"
    puts "   Count: #{issue['count']} events"
    puts "   First seen: #{issue['firstSeen']}"
    puts "   Last seen: #{issue['lastSeen']}"

    if issue['metadata']
      puts "   Type: #{issue['metadata']['type']}" if issue['metadata']['type']
      puts "   Value: #{issue['metadata']['value']}" if issue['metadata']['value']
    end

    puts "   Permalink: #{issue['permalink']}" if issue['permalink']
    puts ""
  end

  puts "=" * 80
end


# Load configuration from .env.sentry
env_file = File.join(__dir__, '.env.sentry')

if File.exist?(env_file)
  File.readlines(env_file).each do |line|
    next if line.strip.empty? || line.start_with?('#')

    if line =~ /^export\s+([^=]+)=(.+)$/
      key, value = $1, $2
      value = value.strip.gsub(/^['"]|['"]$/, '')
      ENV[key] = value
    end
  end
end

# Parse command line options
options = {
  base_url: ENV['SENTRY_URL'] || 'https://sentry.io',
  auth_token: ENV['SENTRY_AUTH_TOKEN'],
  organization: ENV['SENTRY_ORG'],
  project: ENV['SENTRY_PROJECT'],
  limit: 25,
  status: 'unresolved',
  query: nil,
  ssl_verify: ENV['SENTRY_SSL_VERIFY'] != 'false'
}

OptionParser.new do |opts|
  opts.banner = "Usage: fetch_sentry_issues.rb [options]"

  opts.on('-u', '--url URL', 'Sentry base URL (default: https://sentry.io or SENTRY_URL env var)') do |v|
    options[:base_url] = v
  end

  opts.on('-t', '--token TOKEN', 'Sentry auth token (or use SENTRY_AUTH_TOKEN env var)') do |v|
    options[:auth_token] = v
  end

  opts.on('-o', '--org ORG', 'Organization slug (or use SENTRY_ORG env var)') do |v|
    options[:organization] = v
  end

  opts.on('-p', '--project PROJECT', 'Project slug (or use SENTRY_PROJECT env var)') do |v|
    options[:project] = v
  end

  opts.on('-l', '--limit LIMIT', Integer, 'Number of issues to fetch (default: 25)') do |v|
    options[:limit] = v
  end

  opts.on('-s', '--status STATUS', 'Issue status: unresolved, resolved, ignored (default: unresolved)') do |v|
    options[:status] = v
  end

  opts.on('-q', '--query QUERY', 'Additional search query') do |v|
    options[:query] = v
  end

  opts.on('--[no-]ssl-verify', 'Verify SSL certificates (default: true, or use SENTRY_SSL_VERIFY env var)') do |v|
    options[:ssl_verify] = v
  end

  opts.on('-h', '--help', 'Prints this help') do
    puts opts
    exit
  end
end.parse!

# Validate required options
missing = []
missing << 'auth_token' unless options[:auth_token]
missing << 'organization' unless options[:organization]
missing << 'project' unless options[:project]

unless missing.empty?
  puts "Error: Missing required options: #{missing.join(', ')}"
  puts "\nYou can provide these via:"
  puts "  - Command line arguments (-t, -o, -p)"
  puts "  - Environment variables (SENTRY_AUTH_TOKEN, SENTRY_ORG, SENTRY_PROJECT)"
  puts "\nExample:"
  puts "  export SENTRY_URL=https://sentry.example.com"
  puts "  export SENTRY_AUTH_TOKEN=your-token-here"
  puts "  export SENTRY_ORG=your-org-slug"
  puts "  export SENTRY_PROJECT=tender"
  puts "  ./script/fetch_sentry_issues.rb --limit 10"
  exit 1
end

# Fetch issues
client = SentryClient.new(
  base_url: options[:base_url],
  auth_token: options[:auth_token],
  organization: options[:organization],
  project: options[:project],
  ssl_verify: options[:ssl_verify]
)

puts "Fetching issues..."
puts "=" * 80

issues = client.fetch_issues(
  limit: options[:limit],
  query: options[:query],
  status: options[:status]
)

display_issues(issues)
