# frozen_string_literal: true

require_relative "bench_helper"
require "json"
require "stringio"

# End to end without a model: a scripted client looks the answer up with whichever tools a trial offers, and
# answers from what the tool returned, so a pass proves the MCP server, the file tools, the grader and the
# report are wired together.
class BenchRunnerTest < Minitest::Test
  include BenchHelpers

  TASK_ID = "rails-8.1-sqlite3/order-items-columns"

  def looking_up_client
    ScriptedClient.new(lambda do |params|
      next look_up(params) if params[:messages].size == 1

      result = last_tool_result(params)
      count = if params[:tools].any? { |tool| tool[:name] == "rails_schema" }
                JSON.parse(result)["tables"].first["columns"].size
              else
                result[/create_table "order_items".*?^\s*end$/m].scan(/^\s*t\.\w+ "/).size
              end
      reply("Found it.\nANSWER: {\"count\": #{count}}")
    end)
  end

  def look_up(params)
    if params[:tools].any? { |tool| tool[:name] == "rails_schema" }
      tool_use("rails_schema", { table: "order_items" })
    else
      tool_use("read_file", { path: "db/schema.rb" })
    end
  end

  def run_bench(client, conditions: PassK::Runner::CONDITIONS, trials: 2)
    agent = PassK::Agent.new(client: client)
    runner = PassK::Runner.new(tasks: [task(TASK_ID)], conditions: conditions, trials: trials, agent: agent,
                               corpus_dir: PassK::CORPUS_DIR, jobs: 2, log: StringIO.new)
    [runner, runner.call]
  end

  def test_runs_every_trial_under_each_condition
    _runner, records = run_bench(looking_up_client)

    assert_equal [%w[tools 1], %w[tools 2], %w[files 1], %w[files 2]],
                 records.map { |r| [r[:condition], r[:trial].to_s] }
    assert(records.all? { |r| r[:pass] && r[:status] == :answered }, records.map { |r| r[:grade_error] }.inspect)
    assert_equal %w[rails_schema rails_schema read_file read_file], records.map { |r| r[:tool_calls].first[:name] }
    assert_equal({ "count" => 3 }, records.first[:answer])
  end

  def test_report_scores_and_writes_both_files
    _runner, records = run_bench(looking_up_client)
    report = PassK::Report.new(records, tasks: [task(TASK_ID)], conditions: PassK::Runner::CONDITIONS, ks: [1, 2],
                                        meta: { "Model" => "scripted" })

    assert_in_delta 1.0, report.summary["tools"][:pass_hat_k][2]
    assert_equal 2, report.summary["files"][:trials]
    assert_in_delta 1.0, report.summary["files"][:tool_calls_per_trial]

    Dir.mktmpdir do |dir|
      report.write(dir)
      results = JSON.parse(File.read(File.join(dir, "results.json")))
      assert_equal 4, results["trials"].size
      assert_equal "answered", results["trials"].first["status"]
      markdown = File.read(File.join(dir, "report.md"))
      assert_includes markdown, "| tools | 1.00 | 1.00 |"
      assert_includes markdown, "| #{TASK_ID} | 2/2 | 2/2 |"
    end
  end

  def test_report_lists_unstable_tasks_and_leaves_errors_out
    answers = [reply("ANSWER: {\"count\": 3}"), reply("ANSWER: {\"count\": 2}"), ->(_) { raise api_error(529) }]
    client = ScriptedClient.new(*answers, reply("ANSWER: {\"count\": 3}"))
    _runner, records = run_bench(client, conditions: ["files"], trials: 4)
    report = PassK::Report.new(records, tasks: [task(TASK_ID)], conditions: ["files"], ks: [1, 3])

    assert_equal 3, report.summary["files"][:trials]
    assert_equal 1, report.summary["files"][:errors]
    assert_in_delta 2.0 / 3, report.summary["files"][:pass_hat_k][1]
    assert_in_delta 0.0, report.summary["files"][:pass_hat_k][3]
    assert_includes report.markdown, "- files #{TASK_ID}: 2/3; wrong answers: {\"count\":2}"
    assert_includes report.markdown, "## Errors (not scored)"
  end

  def test_an_abort_stops_the_run_and_keeps_what_finished
    client = ScriptedClient.new(->(_) { raise api_error(401) })
    runner = PassK::Runner.new(tasks: [task(TASK_ID)], conditions: ["files"], trials: 3,
                               agent: PassK::Agent.new(client: client), corpus_dir: PassK::CORPUS_DIR, log: StringIO.new)

    error = assert_raises(PassK::Abort) { runner.call }
    assert_match(/AuthenticationError/, error.message)
    assert_empty runner.records
  end

  def test_unknown_conditions_are_rejected
    assert_raises(ArgumentError) do
      PassK::Runner.new(tasks: [], conditions: ["guess"], trials: 1, agent: nil, corpus_dir: PassK::CORPUS_DIR)
    end
  end
end
