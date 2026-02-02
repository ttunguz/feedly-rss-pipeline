#!/usr/bin/env ruby
# frozen_string_literal: true

require_relative 'feedly_client'
require_relative 'url_extractor'
require_relative 'startup_validator'
require_relative 'attio_checker'
require 'logger'
require 'json'

class FeedlyPipeline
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
      else
        @logger.info("  → ✗ Rejected : #{validation[:reason]}")
      end

      # Rate limiting (be nice to APIs)
      sleep 0.5
    end

    @logger.info("Pipeline complete : #{qualifying_startups.size} qualifying startups found")

    {
      qualifying_startups: qualifying_startups,
      processed_articles: articles.size,
      urls_extracted: all_domains.size
    }
  end
end
