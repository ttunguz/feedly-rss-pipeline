#!/usr/bin/env ruby
# frozen_string_literal: true

require 'json'
require 'logger'
require_relative 'local_llm_client'

# Processes articles in chunks to avoid context size limits
class ChunkedSummarizer
  CHUNK_SIZE = 10 # Process 10 articles at a time to stay under 2048 token limit

  def initialize(logger: Logger.new(STDOUT), use_local: true)
    @logger = logger
    @use_local = use_local
    @local_client = LocalLLMClient.new(logger: logger) if use_local
  end

  def summarize_articles(articles)
    model_name = @use_local ? 'Local Qwen3-8B (chunked)' : 'Claude Haiku'
    @logger.info("Summarizing #{articles.length} articles with #{model_name}")

    # Prepare article data
    article_data = articles.map do |article|
      {
        title: article['title'],
        summary: article['summary']&.[]('content') || article['content']&.[]('content') || '',
        url: article['canonicalUrl'] || article['alternate']&.first&.[]('href'),
        published: article['published']
      }
    end

    # Process in chunks
    chunks = article_data.each_slice(CHUNK_SIZE).to_a
    @logger.info("Processing #{chunks.length} chunks of #{CHUNK_SIZE} articles each")

    chunk_summaries = []
    chunks.each_with_index do |chunk, idx|
      @logger.info("Processing chunk #{idx + 1}/#{chunks.length}...")
      summary = summarize_chunk(chunk)
      chunk_summaries << summary if summary
    end

    return nil if chunk_summaries.empty?

    # Concatenate summaries (skip synthesis to avoid context limit)
    format_final_digest(chunk_summaries, article_data.length)
  end

  private

  def summarize_chunk(chunk)
    prompt = build_chunk_prompt(chunk)

    result = if @use_local && @local_client&.health_check
               call_local_llm(prompt)
             else
               call_claude_haiku(prompt)
             end

    result
  end

  def build_chunk_prompt(chunk)
    <<~PROMPT
      Analyze these RSS articles for a VC firm (Theory Ventures) focused on AI & infrastructure.

      For each key theme, provide:
      1. **Theme title** (5-10 words)
      2. **Why it matters for VCs** (2-3 sentences explaining investment implications, market dynamics, or competitive landscape shifts)
      3. **Key players** (companies, technologies, or people driving this theme)
      4. **Investment thesis angle** (how this connects to early-stage opportunities)

      For notable articles:
      - Title & source
      - **Deep insight** (not just summary - explain the "so what" for investors)
      - Mentioned companies with context (stage, funding, relevance)
      - Technology/market validation signals

      For investment signals:
      - Funding rounds with amounts & investors
      - Product launches with traction indicators
      - Market trends with quantitative data points
      - Competitive moves that create opportunities

      **Critical:** Prioritize depth over breadth. 3 well-analyzed themes > 10 surface-level bullets.

      **Articles:**

      #{format_articles_for_prompt(chunk)}

      Format in Markdown with clear sections.
    PROMPT
  end

  def format_articles_for_prompt(articles)
    articles.map.with_index do |article, idx|
      summary_text = article[:summary][0..300] # Truncate to 300 chars
      <<~ARTICLE
        ---
        **#{idx + 1}. #{article[:title]}**
        URL: #{article[:url]}
        #{summary_text}...
      ARTICLE
    end.join("\n")
  end

  def format_final_digest(chunk_summaries, total_articles)
    # Format the digest by organizing all chunk summaries
    sections = {
      themes: [],
      articles: [],
      signals: []
    }

    # Extract sections from each chunk
    chunk_summaries.each do |summary|
      # Simple section extraction (could be improved with better parsing)
      sections[:themes] << extract_section(summary, 'Key Themes', 'Top Articles')
      sections[:articles] << extract_section(summary, 'Top Articles', 'Investment Signals')
      sections[:signals] << extract_section(summary, 'Investment Signals', nil)
    end

    # Build final digest
    <<~DIGEST
# Theory Ventures Daily Digest

## Key Themes
#{sections[:themes].compact.reject(&:empty?).join("\n\n")}

## Top Articles
#{sections[:articles].compact.reject(&:empty?).join("\n\n")}

## Investment Signals
#{sections[:signals].compact.reject(&:empty?).join("\n\n")}
    DIGEST
  end

  def extract_section(text, start_marker, end_marker)
    return '' unless text

    start_idx = text.index(start_marker)
    return '' unless start_idx

    start_idx += start_marker.length

    end_idx = end_marker ? text.index(end_marker, start_idx) : text.length
    end_idx ||= text.length

    text[start_idx...end_idx].strip
  end

  def call_local_llm(prompt)
    messages = [{ role: 'user', content: prompt }]
    @local_client.chat_completion(messages: messages, max_tokens: 2000)
  end

  def call_claude_haiku(prompt)
    require 'net/http'

    api_key = ENV['ANTHROPIC_API_KEY']
    return nil unless api_key

    uri = URI('https://api.anthropic.com/v1/messages')
    http = Net::HTTP.new(uri.host, uri.port)
    http.use_ssl = true
    http.read_timeout = 120

    request = Net::HTTP::Post.new(uri)
    request['x-api-key'] = api_key
    request['anthropic-version'] = '2023-06-01'
    request['content-type'] = 'application/json'

    request.body = {
      model: 'claude-3-5-haiku-20241022',
      max_tokens: 2000,
      messages: [{ role: 'user', content: prompt }]
    }.to_json

    response = http.request(request)

    if response.code == '200'
      data = JSON.parse(response.body)
      data.dig('content', 0, 'text')
    else
      @logger.error("Claude API error: #{response.code} - #{response.body}")
      nil
    end
  rescue StandardError => e
    @logger.error("Error calling Claude: #{e.message}")
    nil
  end
end
