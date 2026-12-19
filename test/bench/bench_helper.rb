# frozen_string_literal: true

require_relative "../test_helper"
require_relative "../../bench/pass_k"

# Stand-ins for the Anthropic SDK's response objects, and a client that replays scripted turns. Each script
# entry is a response, or a lambda that receives the request params and returns one (or raises).
module BenchHelpers
  Block = Struct.new(:type, :text, :id, :name, :input, keyword_init: true)
  Usage = Struct.new(:input_tokens, :output_tokens, :cache_read_input_tokens, :cache_creation_input_tokens,
                     keyword_init: true)
  Response = Struct.new(:content, :stop_reason, :usage, keyword_init: true)

  class ScriptedClient
    attr_reader :requests

    def initialize(*script)
      @script = script
      @requests = []
      @lock = Mutex.new
    end

    def messages
      self
    end

    def create(**params)
      step = @lock.synchronize do
        @requests << params.merge(messages: params[:messages].dup) # the agent keeps appending to its array
        @script.size > 1 ? @script.shift : @script.first
      end
      step.respond_to?(:call) ? step.call(params) : step
    end
  end

  module_function

  def usage(input = 100, output = 20)
    Usage.new(input_tokens: input, output_tokens: output, cache_read_input_tokens: nil,
              cache_creation_input_tokens: 0)
  end

  def tool_use(name, input = {}, id: "toolu_#{name}")
    Response.new(content: [Block.new(type: :tool_use, id: id, name: name, input: input)], stop_reason: :tool_use,
                 usage: usage)
  end

  def reply(text, stop_reason: :end_turn)
    Response.new(content: [Block.new(type: :text, text: text)], stop_reason: stop_reason, usage: usage)
  end

  def api_error(status)
    Anthropic::Errors::APIStatusError.for(url: URI("https://api.anthropic.com/v1/messages"), status: status,
                                          headers: {}, body: nil, request: nil, response: nil, message: "status #{status}")
  end

  # The last tool_result text the client sent back, from the latest request's messages.
  def last_tool_result(params)
    params[:messages].last[:content].find { |block| block[:type] == "tool_result" }[:content]
  end

  def tasks
    @tasks ||= PassK::Task.load(PassK::TASKS_FILE)
  end

  def task(id)
    tasks.find { |t| t.id == id } or raise ArgumentError, "no task #{id}"
  end
end
