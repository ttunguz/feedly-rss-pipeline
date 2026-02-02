#!/usr/bin/env ruby
require 'uri'
require 'set'

class URLExtractor
  BLOCKLIST_DOMAINS = Set.new([
    'twitter.com', 'x.com', 'linkedin.com', 'facebook.com', 'instagram.com',
    'youtube.com', 'reddit.com', 'medium.com', 'substack.com',
    'nytimes.com', 'wsj.com', 'bloomberg.com', 'reuters.com', 'techcrunch.com',
    'github.com', 'gitlab.com', 'stackoverflow.com',
    'cloudfront.net', 'amazonaws.com', 'googleapis.com', 'cloudflare.com',
    'google.com', 'microsoft.com', 'apple.com', 'amazon.com'
  ])

  def extract_urls(article)
    urls = Set.new

    # Extract from content
    if article['content'] && article['content']['content']
      urls.merge(extract_from_html(article['content']['content']))
    end

    # Extract from summary
    if article['summary'] && article['summary']['content']
      urls.merge(extract_from_html(article['summary']['content']))
    end

    # Extract canonical URL
    if article['canonicalUrl']
      urls.add(article['canonicalUrl'])
    end

    # Extract alternate URLs
    if article['alternate']
      article['alternate'].each do |alt|
        urls.add(alt['href']) if alt['href']
      end
    end

    # Filter & normalize
    urls.map { |url| normalize_url(url) }
        .compact
        .reject { |domain| blocked?(domain) }
  end

  private

  def extract_from_html(html)
    # Simple regex-based URL extraction
    html.scan(/https?:\/\/[^\s"'<>]+/).to_set
  end

  def normalize_url(url)
    uri = URI.parse(url)
    return nil unless uri.host

    # Extract domain (remove www prefix)
    domain = uri.host.downcase.sub(/^www\./, '')
    domain
  rescue URI::InvalidURIError
    nil
  end

  def blocked?(domain)
    BLOCKLIST_DOMAINS.any? { |blocked| domain.include?(blocked) }
  end
end
