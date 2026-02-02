#!/usr/bin/env ruby
# frozen_string_literal: true

require 'json'
require 'open3'

class StartupValidator
  HARMONIC_EXECUTOR = '/Users/tomasztunguz/Documents/coding/code-mode/rust/target/release/execute'
  MAX_FUNDING_USD = 50_000_000 # $50M

  def initialize(max_funding: MAX_FUNDING_USD)
    @max_funding = max_funding
  end

  # Validate if company meets criteria via Harmonic API
  # Returns: { valid: true/false, reason: "...", company_data: {...}, needs_manual_review: true/false }
  def validate(domain)
    return { valid: false, reason: 'Empty domain', needs_manual_review: false } if domain.nil? || domain.empty?

    # Query Harmonic API via Rust executor
    harmonic_data = fetch_harmonic_data(domain)

    # If not found in Harmonic, flag for manual review
    unless harmonic_data
      return {
        valid: false,
        reason: 'Company not found in Harmonic',
        needs_manual_review: true,
        domain: domain
      }
    end

    # Extract founding date & funding
    founded_year = extract_founded_year(harmonic_data)
    total_funding = extract_total_funding(harmonic_data)

    # Validate criteria
    current_year = Time.now.year
    founded_recently = founded_year && (current_year - founded_year <= 3)
    low_funding = total_funding && total_funding < @max_funding

    if founded_recently && low_funding
      { valid: true, reason: 'Meets criteria', company_data: harmonic_data, needs_manual_review: false }
    else
      reasons = []
      reasons << "Founded #{founded_year} (>3 years ago)" unless founded_recently
      reasons << "Funding $#{total_funding / 1_000_000}M (>$50M)" unless low_funding
      { valid: false, reason: reasons.join(', '), company_data: harmonic_data, needs_manual_review: false }
    end
  rescue StandardError => e
    { valid: false, reason: "Error : #{e.message}", needs_manual_review: false }
  end

  private

  def fetch_harmonic_data(domain)
    code = "HarmonicAPI.fetch_company(domain_or_url: '#{domain}')"
    stdout, stderr, status = Open3.capture3(HARMONIC_EXECUTOR, '--code', code)

    return nil unless status.success?

    result = JSON.parse(stdout)
    return nil unless result['success']

    result['data']
  rescue JSON::ParserError, StandardError
    nil
  end

  def extract_founded_year(data)
    return nil unless data

    # Try multiple fields
    founded_date = data['founded_date'] || data['foundedDate'] || data['founded']
    return nil unless founded_date

    # Parse year from date string (YYYY-MM-DD or just YYYY)
    match = founded_date.to_s.match(/(\d{4})/)
    match ? match[1].to_i : nil
  end

  def extract_total_funding(data)
    return nil unless data

    # Try multiple fields
    funding_str = data['total_funding'] || data['totalFunding'] || data['funding']
    return nil unless funding_str

    # Parse funding amount (handles "$50M", "50000000", etc.)
    parse_funding_amount(funding_str)
  end

  def parse_funding_amount(str)
    str = str.to_s.gsub(/[$,]/, '')

    # Handle "50M", "50 million", etc.
    if str =~ /(\d+(?:\.\d+)?)\s*M/i
      ($1.to_f * 1_000_000).to_i
    elsif str =~ /(\d+(?:\.\d+)?)\s*B/i
      ($1.to_f * 1_000_000_000).to_i
    elsif str =~ /^\d+$/
      str.to_i
    else
      nil
    end
  end
end
