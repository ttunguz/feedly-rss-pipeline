require 'json'
require 'logger'
require 'tempfile'
require_relative 'local_llm_client'

class NewsSummarizer
  def initialize(logger: Logger.new(STDOUT), use_local: true)
    @logger = logger
    @use_local = use_local
    @local_client = LocalLLMClient.new(logger: logger) if use_local
  end

  def summarize_articles(articles)
    model_name = @use_local ? 'Local Qwen3-8B' : 'Claude Haiku'
    @logger.info("Summarizing #{articles.length} articles with #{model_name}")

    # Prepare article data for summarization
    article_data = articles.map do |article|
      {
        title: article['title'],
        summary: article['summary']&.[]('content') || article['content']&.[]('content') || '',
        url: article['canonicalUrl'] || article['alternate']&.first&.[]('href'),
        published: article['published']
      }
    end

    # Build prompt
    prompt = build_summarization_prompt(article_data)

    # Call appropriate LLM
    result = if @use_local
               call_local_llm(prompt)
             else
               call_claude_haiku(prompt)
             end

    if result
      @logger.info("Successfully generated news digest")
      result
    else
      @logger.error("Failed to generate digest")
      nil
    end
  end

  private

  def call_local_llm(prompt)
    unless @local_client&.health_check
      @logger.warn("Local LLM server not available, falling back to Claude Haiku")
      return call_claude_haiku(prompt)
    end

    messages = [
      {
        role: 'user',
        content: prompt
      }
    ]

    result = @local_client.chat_completion(messages: messages, max_tokens: 2000)

    if result.nil? || result.strip.empty?
      @logger.warn("Local LLM returned empty result, falling back to Claude Haiku")
      call_claude_haiku(prompt)
    else
      result
    end
  end

  def call_claude_haiku(prompt)
    require 'net/http'
    require 'json'
    
    api_key = ENV['ANTHROPIC_API_KEY']
    unless api_key
      @logger.error("Missing ANTHROPIC_API_KEY environment variable")
      return nil
    end
    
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
      messages: [
        {
          role: 'user',
          content: prompt
        }
      ]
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
    @logger.error("Error calling Claude API: #{e.message}")
    nil
  end

  def build_summarization_prompt(articles)
    <<~PROMPT
      You are analyzing RSS feed articles for a venture capital firm (Theory Ventures) focused on early-stage AI & infrastructure startups.

      Generate a concise daily digest with:

      1. **Key Themes** (2-3 themes, 1 sentence each)
      2. **Top Articles** (5-7 articles grouped by theme)
         - Title & source
         - Key insight (1-2 sentences)
         - Mentioned companies/startups (if any)
      3. **Investment Signals** (if any)
         - Funding announcements
         - Product launches
         - Market trends

      Keep it concise, actionable & relevant for VC deal flow.

      **Articles to summarize:**

      #{format_articles_for_prompt(articles)}

      Format the output in clean Markdown.
    PROMPT
  end

  def format_articles_for_prompt(articles)
    articles.map.with_index do |article, idx|
      <<~ARTICLE
        ---
        **Article #{idx + 1}:**
        Title: #{article[:title]}
        Published: #{Time.at(article[:published] / 1000).strftime('%Y-%m-%d') rescue 'Unknown'}
        URL: #{article[:url]}
        
        Summary:
        #{article[:summary][0..500]}...
        
      ARTICLE
    end.join("\n")
  end
end
