#!/usr/bin/env ruby
require 'net/http'
require 'json'
require 'uri'
require 'dotenv'

Dotenv.load

class FeedlyClient
  BASE_URL = 'https://cloud.feedly.com/v3'

  def initialize
    @access_token = ENV['FEEDLY_ACCESS_TOKEN']
    @user_id = ENV['FEEDLY_USER_ID']
    raise "Missing FEEDLY_ACCESS_TOKEN" unless @access_token
    raise "Missing FEEDLY_USER_ID" unless @user_id
  end

  def get_subscriptions
    url = URI("#{BASE_URL}/subscriptions")
    response = make_request(url)
    JSON.parse(response.body)
  end

  def get_stream_contents(stream_id, count: 100, continuation: nil)
    url = URI("#{BASE_URL}/streams/contents")
    params = {
      'streamId' => stream_id,
      'count' => count
    }
    params['continuation'] = continuation if continuation
    url.query = URI.encode_www_form(params)

    response = make_request(url)
    JSON.parse(response.body)
  end

  def get_all_articles(max_articles: 1000)
    stream_id = "user/#{@user_id}/category/global.all"
    articles = []
    continuation = nil

    loop do
      puts "Fetching batch (total so far: #{articles.length})..."
      result = get_stream_contents(stream_id, count: 100, continuation: continuation)

      batch = result['items'] || []
      articles.concat(batch)

      continuation = result['continuation']
      break if continuation.nil? || articles.length >= max_articles

      sleep(0.5) # Rate limiting
    end

    articles
  end

  private

  def make_request(url)
    http = Net::HTTP.new(url.host, url.port)
    http.use_ssl = true

    request = Net::HTTP::Get.new(url)
    request['Authorization'] = "Bearer #{@access_token}"

    response = http.request(request)

    unless response.is_a?(Net::HTTPSuccess)
      raise "Feedly API error: #{response.code} - #{response.body}"
    end

    response
  end
end
