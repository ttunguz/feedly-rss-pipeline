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
