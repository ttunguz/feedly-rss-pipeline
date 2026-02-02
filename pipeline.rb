#!/usr/bin/env ruby
require_relative 'feedly_client'
require_relative 'url_extractor'
require_relative 'startup_validator'
require_relative 'attio_checker'
require 'sqlite3'
require 'logger'

class FeedlyPipeline
  def initialize(dry_run: true)
    @dry_run = dry_run
    @feedly = FeedlyClient.new
    @extractor = URLExtractor.new
    @validator = StartupValidator.new('/Users/tomasztunguz/Documents/coding/code-mode/rust/target/release/execute')
    @attio = AttioChecker.new('/Users/tomasztunguz/Documents/coding/code-mode/rust/target/release/execute')

    @db = SQLite3::Database.new(File.expand_path('~/Documents/coding/feedly/processed_articles.db'))
    @logger = Logger.new(File.expand_path('~/Documents/coding/feedly/logs/feedly.log'))

    setup_database
  end

  def run(max_articles: 1000)
    @logger.info "Starting pipeline (dry_run: #{@dry_run}, max_articles: #{max_articles})"

    articles = @feedly.get_all_articles(max_articles: max_articles)
    @logger.info "Fetched #{articles.length} articles"

    qualifying_companies = []
    processed_count = 0
    skipped_count = 0

    articles.each do |article|
      article_id = article['id']

      if processed?(article_id)
        skipped_count += 1
        next
      end

      urls = @extractor.extract_urls(article)

      urls.each do |domain|
        # Skip if already in Attio
        if @attio.exists?(domain)
          @logger.info "Skipping #{domain} (already in Attio)"
          next
        end

        # Validate via Harmonic
        validation = @validator.validate(domain)

        if validation[:valid]
          @logger.info "✓ Qualifying company: #{domain}"
          qualifying_companies << {
            domain: domain,
            company_data: validation[:company],
            source_article: {
              title: article['title'],
              url: article['canonicalUrl'] || article['alternate']&.first&.dig('href'),
              published: article['published']
            }
          }
        else
          @logger.info "✗ Rejected #{domain}: #{validation[:reason]}"
        end
      end

      mark_processed(article_id)
      processed_count += 1

      sleep(0.1) # Rate limiting
    end

    @logger.info "Processed #{processed_count} new articles (skipped #{skipped_count})"
    @logger.info "Found #{qualifying_companies.length} qualifying companies"

    qualifying_companies
  end

  def generate_report(companies)
    date = Time.now.strftime('%Y-%m-%d')
    report_path = File.expand_path("~/Documents/coding/feedly/reports/#{date}-qualifying-startups.md")

    File.open(report_path, 'w') do |f|
      f.puts "# Feedly RSS Qualifying Startups - #{date}"
      f.puts
      f.puts "**Mode:** #{@dry_run ? 'DRY RUN' : 'LIVE'}"
      f.puts "**Found:** #{companies.length} qualifying companies"
      f.puts

      companies.each do |company|
        f.puts "## #{company[:company_data][:name] || company[:domain]}"
        f.puts
        f.puts "- **Domain:** #{company[:domain]}"
        f.puts "- **Founded:** #{company[:company_data][:founded]}"
        f.puts "- **Funding:** #{format_funding(company[:company_data][:funding])}"
        f.puts "- **Description:** #{company[:company_data][:description]}"
        f.puts
        f.puts "**Source Article:**"
        f.puts "- Title: #{company[:source_article][:title]}"
        f.puts "- URL: #{company[:source_article][:url]}"
        f.puts
        f.puts "---"
        f.puts
      end
    end

    @logger.info "Report written to #{report_path}"
    report_path
  end

  private

  def setup_database
    @db.execute <<-SQL
      CREATE TABLE IF NOT EXISTS processed_articles (
        article_id TEXT PRIMARY KEY,
        processed_at INTEGER
      )
    SQL
  end

  def processed?(article_id)
    result = @db.execute('SELECT 1 FROM processed_articles WHERE article_id = ?', [article_id])
    !result.empty?
  end

  def mark_processed(article_id)
    @db.execute('INSERT INTO processed_articles (article_id, processed_at) VALUES (?, ?)',
                [article_id, Time.now.to_i])
  end

  def format_funding(amount)
    return 'Unknown' unless amount
    "$#{(amount / 1_000_000.0).round(1)}M"
  end
end
