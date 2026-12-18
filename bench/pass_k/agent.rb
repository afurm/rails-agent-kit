# frozen_string_literal: true

require "anthropic"

module PassK
  # Raised when no trial can succeed (bad credentials, unknown model, a request the API rejects), so the run
  # stops instead of failing every remaining trial the same way.
  class Abort < StandardError; end

  # Runs one trial: the model answers one question, calling tools until it replies without a tool call.
  #
  # The loop is written out (not the SDK's tool runner) so every tool call, stop reason and token count can be
  # recorded. `client` is an Anthropic::Client, or any object whose messages.create returns the same shape;
  # the tests pass a scripted one.
  class Agent
    Result = Struct.new(:status, :text, :tool_calls, :usage, :turns, :seconds, :error, keyword_init: true)

    USAGE_KEYS = %i[input_tokens output_tokens cache_read_input_tokens cache_creation_input_tokens].freeze

    DEFAULT_MODEL = "claude-opus-5-5"
    DEFAULT_EFFORT = "medium"
    MAX_TURNS = 12
    MAX_TOKENS = 16_000

    def initialize(client:, model: DEFAULT_MODEL, effort: DEFAULT_EFFORT, max_turns: MAX_TURNS, max_tokens: MAX_TOKENS)
      @client = client
      @model = model
      @effort = effort
      @max_turns = max_turns
      @max_tokens = max_tokens
    end

    def run(question:, tools:)
      started = monotonic
      state = { tool_calls: [], usage: USAGE_KEYS.to_h { |key| [key, 0] }, turns: 0 }
      status, text, error = loop_turns(question, tools, state)
      Result.new(status: status, text: text, error: error, seconds: (monotonic - started).round(2), **state)
    end

    private

    def loop_turns(question, tools, state)
      messages = [{ role: "user", content: question }]
      @max_turns.times do
        response = create(messages, tools)
        state[:turns] += 1
        add_usage(state[:usage], response.usage)
        messages << { role: "assistant", content: response.content }

        case response.stop_reason
        when :tool_use then messages << { role: "user", content: run_tools(response.content, tools, state) }
        when :end_turn, :stop_sequence then return [:answered, final_text(response), nil]
        when :pause_turn then next
        else return [response.stop_reason || :unknown, final_text(response), nil]
        end
      end
      [:max_turns, nil, nil]
    rescue Anthropic::Errors::AuthenticationError, Anthropic::Errors::PermissionDeniedError,
           Anthropic::Errors::PaymentRequiredError, Anthropic::Errors::NotFoundError,
           Anthropic::Errors::BadRequestError => e
      raise Abort, api_error(e)
    rescue Anthropic::Errors::APIStatusError, Anthropic::Errors::APIConnectionError => e
      # Rate limits, overload, 5xx and network failures that outlast the SDK's own retries: the trial is
      # recorded as an error and left out of the scores, since it says nothing about the agent.
      [:error, nil, api_error(e)]
    rescue Anthropic::Errors::Error => e
      # Anything else from the SDK (no usable credentials, a client misconfiguration) hits every trial alike.
      raise Abort, api_error(e)
    end

    def create(messages, tools)
      params = {
        model: @model,
        max_tokens: @max_tokens,
        system_: system_prompt(tools),
        tools: tools.definitions,
        messages: messages,
        cache_control: { type: "ephemeral" }
      }
      params[:output_config] = { effort: @effort } if @effort
      @client.messages.create(**params)
    end

    def system_prompt(tools)
      "You answer questions about a Rails app. Look the answer up with the tools; do not guess. " \
        "#{tools.instructions}\n\nWhen you have the answer, end your reply with one line: `ANSWER:` followed by " \
        "the JSON object the question asks for. Write nothing after that line."
    end

    def run_tools(content, tools, state)
      content.select { |block| block.type == :tool_use }.map do |block|
        text, is_error = call_tool(tools, block)
        state[:tool_calls] << { name: block.name, input: block.input, error: is_error }
        { type: "tool_result", tool_use_id: block.id, content: text.empty? ? "(empty)" : text, is_error: is_error }
      end
    end

    def call_tool(tools, block)
      tools.call(block.name, block.input)
    rescue StandardError => e
      ["The tool failed: #{e.message}", true]
    end

    def final_text(response)
      response.content.select { |block| block.type == :text }.map(&:text).join("\n")
    end

    def add_usage(totals, usage)
      USAGE_KEYS.each { |key| totals[key] += usage.public_send(key).to_i }
    end

    def api_error(error)
      "#{error.class.name.split('::').last}: #{error.message}"
    end

    def monotonic
      Process.clock_gettime(Process::CLOCK_MONOTONIC)
    end
  end
end
