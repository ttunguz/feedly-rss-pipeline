#!/usr/bin/env ruby
# frozen_string_literal: true

require 'uri'

class URLExtractor
  # Blocklist of domains to exclude (news sites, social media, CDNs, etc.)
  BLOCKLIST = %w[
    twitter.com x.com linkedin.com facebook.com instagram.com
    youtube.com vimeo.com
    techcrunch.com theverge.com wired.com arstechnica.com
    nytimes.com wsj.com bloomberg.com reuters.com
    medium.com substack.com
    github.com gitlab.com
    cloudflare.com fastly.com cloudfront.net
    google.com amazon.com microsoft.com
    feedly.com feedburner.com
  ].freeze

  def initialize(blocklist: BLOCKLIST)
    @blocklist = blocklist.map(&:downcase)
  end

  # Extract URLs from article content
  def extract_urls(article)
    urls = []

    # Extract from content/summary
    content = article.dig('summary', 'content') || article.dig('content', 'content') || ''
    urls += extract_from_html(content)

    # Extract from canonicalUrl (primary article URL)
    canonical = article['canonicalUrl']
    urls << canonical if canonical

    # Extract from alternate links
    alternates = article['alternate'] || []
    alternates.each do |alt|
      urls << alt['href'] if alt['href']
    end

    # Deduplicate & filter
    urls.uniq.map { |url| normalize_url(url) }.compact.select { |url| startup_like?(url) }
  end

  private

  def extract_from_html(html)
    # Simple regex to extract URLs from HTML content
    html.scan(/https?:\/\/[^\s<>"]+/).map { |url| url.gsub(/[.,;!?]+$/, '') }
  end

  def normalize_url(url)
    uri = URI.parse(url)
    return nil unless uri.scheme && uri.host

    # Remove www prefix
    host = uri.host.downcase.sub(/^www\./, '')
    host
  rescue URI::InvalidURIError
    nil
  end

  def startup_like?(domain)
    return false if domain.nil? || domain.empty?

    # Filter out blocklisted domains
    @blocklist.none? { |blocked| domain.include?(blocked) }
  end
end
