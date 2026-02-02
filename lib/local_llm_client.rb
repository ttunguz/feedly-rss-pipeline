#!/usr/bin/env ruby
# frozen_string_literal: true

require 'net/http'
require 'json'
require 'uri'

# Client for local llama.cpp server with OpenAI-compatible API
class LocalLLMClient
  def initialize(base_url: 'http://localhost:8082', logger: Logger.new(STDOUT))
    @base_url = base_url
    @logger = logger
  end

  def chat_completion(messages:, max_tokens: 2000, temperature: 0.7)
    uri = URI("#{@base_url}/v1/chat/completions")
    http = Net::HTTP.new(uri.host, uri.port)
    http.read_timeout = 180 # 3 minutes for local inference

    request = Net::HTTP::Post.new(uri)
    request['Content-Type'] = 'application/json'

    request.body = {
      model: 'qwen3-8b',
      messages: messages,
      max_tokens: max_tokens,
      temperature: temperature,
      stream: false
    }.to_json

    @logger.debug("Sending request to local LLM at #{@base_url}")
    response = http.request(request)

    case response.code.to_i
    when 200
      data = JSON.parse(response.body)
      data.dig('choices', 0, 'message', 'content')
    else
      @logger.error("Local LLM API error: #{response.code} - #{response.body}")
      nil
    end
  rescue Errno::ECONNREFUSED
    @logger.error("Cannot connect to local LLM server at #{@base_url}")
    nil
  rescue StandardError => e
    @logger.error("Error calling local LLM: #{e.message}")
    nil
  end

  def health_check
    uri = URI("#{@base_url}/health")
    http = Net::HTTP.new(uri.host, uri.port)
    http.read_timeout = 5

    request = Net::HTTP::Get.new(uri)
    response = http.request(request)

    response.code.to_i == 200
  rescue Errno::ECONNREFUSED
    false
  rescue StandardError
    false
  end
end
