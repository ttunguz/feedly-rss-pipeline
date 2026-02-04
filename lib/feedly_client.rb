#!/usr/bin/env ruby
# frozen_string_literal: true

require 'net/http'
require 'json'
require 'uri'
require 'cgi'
require 'dotenv'

Dotenv.load(File.join(__dir__, '../.env'))

class FeedlyClient
  BASE_URL = 'https://cloud.feedly.com/v3'

  def initialize(access_token: ENV['FEEDLY_ACCESS_TOKEN'], user_id: ENV['FEEDLY_USER_ID'])
    @access_token = access_token
    @user_id = user_id
    raise "Missing FEEDLY_ACCESS_TOKEN" unless @access_token
    raise "Missing FEEDLY_USER_ID" unless @user_id
  end

  # Get all subscriptions (RSS feeds)
  def get_subscriptions
    response = make_request('/subscriptions')
    response.is_a?(Array) ? response : []
  end

  # Get stream contents (articles) from all feeds
  # Supports pagination via continuation token
  def get_stream_contents(continuation: nil, count: 100)
    stream_id = "user/#{@user_id}/category/global.all"
    params = { count: count }
    params[:continuation] = continuation if continuation

    response = make_request("/streams/contents?#{URI.encode_www_form(params)}", stream_id: stream_id)
    response
  end

  # Get articles from a specific feed
  def get_feed_contents(feed_id, continuation: nil, count: 100)
    params = { count: count }
    params[:continuation] = continuation if continuation

    response = make_request("/streams/contents?#{URI.encode_www_form(params)}", stream_id: feed_id)
    response
  end

  private

  def make_request(endpoint, stream_id: nil)
    url = if stream_id
            "#{BASE_URL}/streams/contents?streamId=#{CGI.escape(stream_id)}"
          else
            "#{BASE_URL}#{endpoint}"
          end

    uri = URI(url)
    http = Net::HTTP.new(uri.host, uri.port)
    http.use_ssl = true
    http.read_timeout = 30

    # Configure SSL certificates for launchd environment
    if ENV['SSL_CERT_FILE'] && File.exist?(ENV['SSL_CERT_FILE'])
      http.ca_file = ENV['SSL_CERT_FILE']
    end
    http.verify_mode = OpenSSL::SSL::VERIFY_PEER

    request = Net::HTTP::Get.new(uri)
    request['Authorization'] = "Bearer #{@access_token}"
    request['Content-Type'] = 'application/json'

    response = http.request(request)

    case response.code.to_i
    when 200
      JSON.parse(response.body)
    when 401
      raise "Unauthorized : Invalid access token"
    when 429
      raise "Rate limit exceeded : #{response.body}"
    else
      raise "HTTP #{response.code} : #{response.body}"
    end
  rescue JSON::ParserError => e
    raise "Failed to parse response : #{e.message}"
  rescue StandardError => e
    raise "Request failed : #{e.message}"
  end
end
