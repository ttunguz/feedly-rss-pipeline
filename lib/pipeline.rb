#!/usr/bin/env ruby
# frozen_string_literal: true

require_relative 'feedly_client'
require_relative 'url_extractor'
require_relative 'startup_validator'
require_relative 'attio_checker'
require 'logger'
require 'json'
require 'open3'

class FeedlyPipeline
  RUST_EXECUTOR = '/Users/tomasztunguz/Documents/coding/code-mode/rust/target/release/execute'
  ASANA_PROJECT = 'Agent Tasks'

  def initialize(logger: Logger.new(STDOUT))
    @feedly = FeedlyClient.new
    @extractor = URLExtractor.new
    @validator = StartupValidator.new
    @attio = AttioChecker.new
    @logger = logger
  end

  # Run the full pipeline : fetch articles, extract URLs, validate startups
  # Returns: { qualifying_startups: [...], processed_articles: N, urls_extracted: N }
  def run(max_articles: 100)
    @logger.info("Starting Feedly RSS ingestion pipeline")

    # Fetch articles from all feeds
    @logger.info("Fetching articles from Feedly...")
    response = @feedly.get_stream_contents(count: max_articles)
    articles = response['items'] || []

    @logger.info("Fetched #{articles.size} articles")

    # Extract URLs from all articles
    @logger.info("Extracting URLs from articles...")
    all_domains = []
    articles.each do |article|
      domains = @extractor.extract_urls(article)
      all_domains.concat(domains)
    end
    all_domains.uniq!

    @logger.info("Extracted #{all_domains.size} unique domains")

    # Validate each domain via Harmonic & Attio
    @logger.info("Validating startups via Harmonic & Attio...")
    qualifying_startups = []
    manual_review_companies = []

    all_domains.each_with_index do |domain, idx|
      @logger.info("[#{idx + 1}/#{all_domains.size}] Checking #{domain}...")

      # Check if already in Attio (skip if exists)
      attio_check = @attio.check(domain)
      if attio_check[:exists]
        @logger.info("  → Skipped : Already in Attio")
        next
      end

      # Validate via Harmonic
      validation = @validator.validate(domain)
      if validation[:valid]
        @logger.info("  → ✓ Qualifies : #{validation[:reason]}")
        qualifying_startups << {
          domain: domain,
          harmonic_data: validation[:company_data]
        }
      elsif validation[:needs_manual_review]
        @logger.info("  → ⚠ Needs manual review : #{validation[:reason]}")
        manual_review_companies << domain
      else
        @logger.info("  → ✗ Rejected : #{validation[:reason]}")
      end

      # Rate limiting (be nice to APIs)
      sleep 0.5
    end

    # Create Asana task for companies needing manual review
    if manual_review_companies.any?
      @logger.info("Creating Asana task for #{manual_review_companies.size} companies needing manual review...")
      create_review_task(manual_review_companies)
    end

    @logger.info("Pipeline complete : #{qualifying_startups.size} qualifying startups found")

    {
      qualifying_startups: qualifying_startups,
      processed_articles: articles.size,
      urls_extracted: all_domains.size,
      manual_review_count: manual_review_companies.size
    }
  end

  private

  def create_review_task(domains)
    today = Time.now.strftime('%Y-%m-%d')
    task_title = "[Feedly] Review #{domains.size} Companies Not in Harmonic"

    # Build task notes with domain list & escape special characters
    notes = "Companies found in Feedly articles that need manual review (not found in Harmonic):\\n\\n"
    domains.each do |domain|
      notes += "• #{domain}\\n"
    end
    notes += "\\nAction : Research each company & decide if it should be added to Attio."

    # Create task via TaskAPI (write notes to temp file to avoid escaping issues)
    notes_file = "/tmp/feedly_task_notes_#{Time.now.to_i}.txt"
    File.write(notes_file, notes.gsub("\\n", "\n"))

    # Use file-based approach for notes
    code = <<~RUBY
      notes = File.read('#{notes_file}')
      TaskAPI.create(
        title: '#{task_title.gsub("'", "\\\\'")}',
        assignee: 'tt@theoryvc.com',
        due_date: '#{today}',
        notes: notes,
        project: 'Agent Tasks'
      )
    RUBY

    stdout, stderr, status = Open3.capture3(RUST_EXECUTOR, '--code', code)

    File.delete(notes_file) if File.exist?(notes_file)

    if status.success?
      result = JSON.parse(stdout)
      if result['success']
        @logger.info("✓ Created Asana task : #{task_title}")
      else
        @logger.error("Failed to create Asana task : #{result['error']}")
      end
    else
      @logger.error("Failed to create Asana task : #{stderr}")
    end
  rescue StandardError => e
    @logger.error("Error creating Asana task : #{e.message}")
  end
end
