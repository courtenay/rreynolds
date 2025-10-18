# Sentry Tools

Interactive and command-line tools for browsing Sentry issues and creating tests from production errors.

## Creating a Sentry Internal Integration

Before using these tools, you need to create an internal integration in Sentry to get an auth token:

1. Go to your Sentry organization settings: `https://your-sentry-url/settings/YOUR_ORG/developer-settings/`
2. Click "Create New Integration"
3. Select "Internal Integration"
4. Fill in the integration details:
   - **Name**: `Sentry CLI Tools` (or any name you prefer)
   - **Webhook URL**: Leave blank (not needed)
   - **Redirect URL**: Leave blank (not needed)
5. Set the following **Permissions** (all Read access):
   - **Project**: Read
   - **Issue & Event**: Read
   - **Organization**: Read
6. Click "Save Changes"
7. Copy the generated **Auth Token** - you'll need this for the `.env.sentry` file

The auth token will only be shown once, so make sure to copy it immediately.

## Setup

1. Make sure you have the Sentry configuration in `.env.sentry` (in this directory):
   ```bash
   export SENTRY_URL=https://your-sentry-url
   export SENTRY_AUTH_TOKEN=your-token-here
   export SENTRY_ORG=sentry
   export SENTRY_PROJECT=your-project-name
   ```

2. Install dependencies:
   ```bash
   cd script/sentry_tools
   bundle install
   ```

## Directory Structure

- `tui.rb` - Interactive terminal UI for browsing issues
- `fetch_sentry_issues.rb` - List issues from command line
- `fetch_issue_details.rb` - Get detailed issue information
- `data/` - Saved issue JSON files (gitignored)

## Tools

### Interactive TUI (Recommended)

Browse and search Sentry issues with a nice terminal interface:

```bash
bundle exec ruby tui.rb
```

Features:
- List unresolved/resolved issues
- Search issues
- View detailed stack traces with code context
- Save issue details to JSON files (defaults to `data/` directory)
- Colorized output

### Command Line Tools

#### List Issues

```bash
bundle exec ruby fetch_sentry_issues.rb
```

#### Get Issue Details

Automatically saves to `data/issue_<ID>.json` by default.

```bash
bundle exec ruby fetch_issue_details.rb ISSUE_ID [options]

# Examples:
bundle exec ruby fetch_issue_details.rb 36
bundle exec ruby fetch_issue_details.rb 36 --num-events 10
bundle exec ruby fetch_issue_details.rb 36 --output /tmp/issue_36.json
```

Options:
- `-n, --num-events N` - Number of events to fetch (default: 1)
- `-o, --output FILE` - Save JSON output to file (default: data/issue_<ID>.json)
- `-h, --help` - Show help

## Workflow: From Sentry Issue to Unit Test

1. Use the TUI to browse and identify an issue
2. Save the issue details to a JSON file
3. Analyze the stack trace to understand the error
4. Write a unit test that reproduces the error
5. Fix the code to make the test pass
6. Commit both the test and the fix

Example from Issue #36:
```bash
# 1. Browse issues
bundle exec ruby tui.rb

# 2. Save issue details
# (Use the TUI menu to save to issue_36.json)

# 3. Write test in test/unit/asset_test.rb
# 4. Fix code in app/models/asset.rb
# 5. Run test to verify
```

