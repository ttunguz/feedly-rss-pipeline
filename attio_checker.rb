#!/usr/bin/env ruby
require 'json'

class AttioChecker
  def initialize(attio_api_path)
    @attio_api_path = attio_api_path
  end

  def exists?(domain)
    result = `#{@attio_api_path} --code 'AttioAPI.find(domain: "#{domain}", format: :concise)'`

    return false if $?.exitstatus != 0

    begin
      data = JSON.parse(result)
      data['success'] == true && data['data']
    rescue JSON::ParserError
      false
    end
  end
end
