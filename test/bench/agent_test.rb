# frozen_string_literal: true

require_relative "bench_helper"

class BenchAgentTest < Minitest::Test
  include BenchHelpers

  class FakeTools
    attr_reader :calls

    def initialize(results = {})
      @results = results
      @calls = []
    end

    def instructions
      "Fake tools for a test."
    end

    def definitions
      [{ name: "rails_schema", description: "Schema", input_schema: { type: "object", properties: {} } }]
    end

    def call(name, input)
      @calls << [name, input]
      result = @results.fetch(name) { ["{\"tables\": []}", false] }
      raise result if result.is_a?(Exception)

      result
    end
  end

  def run_agent(client, tools: FakeTools.new, **options)
    PassK::Agent.new(client: client, **options).run(question: "How many columns?", tools: tools)
  end

  def test_calls_tools_until_the_model_answers
    client = ScriptedClient.new(tool_use("rails_schema", { table: "orders" }), reply("ANSWER: {\"count\": 8}"))
    tools = FakeTools.new("rails_schema" => ["{\"columns\": 8}", false])
    result = run_agent(client, tools: tools)

    assert_equal :answered, result.status
    assert_equal "ANSWER: {\"count\": 8}", result.text
    assert_equal [["rails_schema", { table: "orders" }]], tools.calls
    assert_equal [{ name: "rails_schema", input: { table: "orders" }, error: false }], result.tool_calls
    assert_equal 2, result.turns
    assert_equal 200, result.usage[:input_tokens]
    assert_equal 40, result.usage[:output_tokens]

    first, second = client.requests
    assert_equal "claude-opus-5-5", first[:model]
    assert_equal({ effort: "medium" }, first[:output_config])
    assert_equal({ type: "ephemeral" }, first[:cache_control])
    assert_includes first[:system_], "Fake tools for a test."
    assert_includes first[:system_], "ANSWER:"
    assert_equal tools.definitions, first[:tools]

    assert_equal 3, second[:messages].size
    assert_equal "assistant", second[:messages][1][:role]
    tool_result = second[:messages][2][:content].first
    assert_equal "toolu_rails_schema", tool_result[:tool_use_id]
    assert_equal "{\"columns\": 8}", tool_result[:content]
    refute tool_result[:is_error]
  end

  def test_effort_can_be_left_out
    client = ScriptedClient.new(reply("ANSWER: {}"))
    run_agent(client, effort: nil, model: "claude-sonnet-5-5")
    refute client.requests.first.key?(:output_config)
    assert_equal "claude-sonnet-5-5", client.requests.first[:model]
  end

  def test_a_failing_tool_becomes_an_error_result
    client = ScriptedClient.new(tool_use("rails_schema"), reply("ANSWER: {}"))
    result = run_agent(client, tools: FakeTools.new("rails_schema" => RuntimeError.new("boom")))

    assert_equal :answered, result.status
    assert result.tool_calls.first[:error]
    tool_result = last_tool_result(client.requests.last)
    assert_equal "The tool failed: boom", tool_result
  end

  def test_gives_up_after_max_turns
    client = ScriptedClient.new(tool_use("rails_schema"))
    result = run_agent(client, max_turns: 3)

    assert_equal :max_turns, result.status
    assert_equal 3, result.turns
    assert_equal 3, client.requests.size
  end

  def test_other_stop_reasons_end_the_trial
    result = run_agent(ScriptedClient.new(reply("", stop_reason: :refusal)))
    assert_equal :refusal, result.status
  end

  def test_rate_limits_and_server_errors_are_recorded_not_scored
    client = ScriptedClient.new(->(_) { raise api_error(429) })
    result = run_agent(client)

    assert_equal :error, result.status
    assert_match(/RateLimitError/, result.error)
  end

  def test_credential_and_request_errors_abort_the_run
    [401, 403, 404, 400].each do |status|
      client = ScriptedClient.new(->(_) { raise api_error(status) })
      assert_raises(PassK::Abort, "status #{status}") { run_agent(client) }
    end
    client = ScriptedClient.new(->(_) { raise Anthropic::Errors::Error, "no credentials" })
    error = assert_raises(PassK::Abort) { run_agent(client) }
    assert_match(/no credentials/, error.message)
  end
end
