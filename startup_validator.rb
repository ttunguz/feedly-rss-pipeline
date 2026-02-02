#!/usr/bin/env ruby
require 'json'
require 'date'

class StartupValidator
  def initialize(harmonic_api_path)
    @harmonic_api_path = harmonic_api_path
  end

  def validate(domain)
    # Use Code Mode HarmonicAPI via Rust executor
    result = `#{@harmonic_api_path} --code 'HarmonicAPI.fetch_company(domain_or_url: "#{domain}")'`

    return { valid: false, reason: 'API error' } if $?.exitstatus != 0

    begin
      data = JSON.parse(result)
      return { valid: false, reason: 'No data returned' } unless data['success']

      company = data['data'] || data['company']
      return { valid: false, reason: 'No company data' } unless company

      # Check founded date (< 3 years ago)
      if company['founded_date']
        founded = Date.parse(company['founded_date'])
        years_old = (Date.today - founded).to_i / 365.0
        return { valid: false, reason: "Too old (#{years_old.round(1)} years)" } if years_old > 3
      end

      # Check funding amount (< $50M)
      funding = parse_funding(company)
      if funding && funding > 50_000_000
        return { valid: false, reason: "Too much funding ($#{funding / 1_000_000}M)" }
      end

      {
        valid: true,
        company: {
          name: company['name'],
          domain: domain,
          founded: company['founded_date'],
          funding: funding,
          description: company['description']
        }
      }
    rescue JSON::ParserError, ArgumentError => e
      { valid: false, reason: "Parse error: #{e.message}" }
    end
  end

  private

  def parse_funding(company)
    # Try multiple funding fields
    funding_str = company['total_funding'] || company['funding_total'] || company['funding']
    return nil unless funding_str

    # Parse various formats: "$50M", "50000000", "50 million"
    case funding_str.to_s
    when /(\d+\.?\d*)\s*M/i
      $1.to_f * 1_000_000
    when /(\d+\.?\d*)\s*B/i
      $1.to_f * 1_000_000_000
    when /^\d+$/
      funding_str.to_i
    else
      nil
    end
  end
end
