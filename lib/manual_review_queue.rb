#!/usr/bin/env ruby
# frozen_string_literal: true

require 'json'
require 'fileutils'

# Manages queue of companies that need manual review
class ManualReviewQueue
  QUEUE_FILE = File.expand_path('../data/manual_review_queue.json', __dir__)

  def initialize
    FileUtils.mkdir_p(File.dirname(QUEUE_FILE))
    @queue = load_queue
  end

  # Add company to manual review queue
  def add(domain:, article_title:, article_url:, reason:)
    entry = {
      domain: domain,
      article_title: article_title,
      article_url: article_url,
      reason: reason,
      added_at: Time.now.iso8601,
      reviewed: false
    }

    # Avoid duplicates
    existing = @queue.find { |e| e['domain'] == domain }
    return false if existing

    @queue << entry
    save_queue
    true
  end

  # Get all unreviewed companies
  def pending
    @queue.reject { |e| e['reviewed'] }
  end

  # Mark company as reviewed
  def mark_reviewed(domain)
    entry = @queue.find { |e| e['domain'] == domain }
    return false unless entry

    entry['reviewed'] = true
    entry['reviewed_at'] = Time.now.iso8601
    save_queue
    true
  end

  # Export to markdown for review
  def export_markdown(output_path)
    content = <<~HEADER
# Manual Review Queue - #{Time.now.strftime('%Y-%m-%d')}

Companies mentioned in RSS feeds that were not found in Harmonic's database.
These may be:
- Very early-stage startups (pre-funding)
- Stealth companies
- Non-tech companies
- Personal projects/blogs

---

    HEADER

    pending.each do |entry|
      content << <<~ENTRY
## #{entry['domain']}

**Source Article:** [#{entry['article_title']}](#{entry['article_url']})
**Reason:** #{entry['reason']}
**Added:** #{entry['added_at']}

**Action Required:**
- [ ] Visit website: https://#{entry['domain']}
- [ ] Check LinkedIn for founders
- [ ] Search for funding news
- [ ] Add to Attio if relevant (or mark as reviewed)

---

      ENTRY
    end

    File.write(output_path, content)
    output_path
  end

  # Create Asana task with manual review queue
  def create_asana_task
    return nil if pending.empty?

    # Create a summary (Asana has 65KB limit on notes)
    # Group domains to show unique companies only
    unique_domains = pending.map { |e| e['domain'] }.uniq

    task_notes = <<~NOTES
# Manual Review Queue - #{Time.now.strftime('%Y-%m-%d')}

**Total Companies:** #{unique_domains.size}

Companies mentioned in RSS feeds that were not found in Harmonic's database. These may be:
- Very early-stage startups (pre-funding)
- Stealth companies
- Non-tech companies or media sites
- Personal projects/blogs

## Companies to Review

#{unique_domains.sort.map { |d| "- #{d}" }.join("\n")}

## Action Required

For each domain above :
1. Visit website (https://domain.com)
2. Check LinkedIn for founders
3. Search for funding news
4. If relevant startup, add to Attio
5. If not relevant, mark as reviewed

## Full Report

See detailed report with source articles :
`~/Documents/coding/feedly/reports/#{Time.now.strftime('%Y-%m-%d')}-qualifying-startups.md`

    NOTES

    # Create task via TaskAPI
    title = "[Feedly] Review #{unique_domains.size} Companies Not in Harmonic"
    due_date = Time.now.strftime('%Y-%m-%d')

    # Use Open3.capture2 for better control
    require 'open3'

    # Build the code parameter
    code_param = "TaskAPI.create(title: #{title.inspect}, assignee: 'tom', due_date: #{due_date.inspect}, notes: #{task_notes.inspect})"

    stdout, status = Open3.capture2(
      '/Users/tomasztunguz/Documents/coding/code-mode/rust/target/release/execute',
      '--code', code_param
    )

    return { success: false, error: "Command failed with status #{status.exitstatus}" } unless status.success?

    JSON.parse(stdout)
  rescue StandardError => e
    { success: false, error: e.message }
  end

  private

  def load_queue
    return [] unless File.exist?(QUEUE_FILE)

    JSON.parse(File.read(QUEUE_FILE))
  rescue JSON::ParserError, StandardError
    []
  end

  def save_queue
    File.write(QUEUE_FILE, JSON.pretty_generate(@queue))
  end
end
