#!/usr/bin/env ruby
# frozen_string_literal: true

require 'json'
require 'open3'

class AttioChecker
  ATTIO_EXECUTOR = '/Users/tomasztunguz/Documents/coding/code-mode/rust/target/release/execute'

  # Check if company exists in Attio CRM
  # Returns: { exists: true/false, company_data: {...} }
  def check(domain)
    return { exists: false, reason: 'Empty domain' } if domain.nil? || domain.empty?

    attio_data = fetch_attio_data(domain)

    if attio_data
      { exists: true, company_data: attio_data }
    else
      { exists: false, reason: 'Not found in Attio' }
    end
  rescue StandardError => e
    { exists: false, reason: "Error : #{e.message}" }
  end

  private

  def fetch_attio_data(domain)
    code = "AttioAPI.find(domain: '#{domain}')"
    stdout, stderr, status = Open3.capture3(ATTIO_EXECUTOR, '--code', code)

    return nil unless status.success?

    result = JSON.parse(stdout)
    return nil unless result['success']

    result['data']
  rescue JSON::ParserError, StandardError
    nil
  end
end
