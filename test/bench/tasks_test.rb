# frozen_string_literal: true

require_relative "bench_helper"
require "json"

# Checks every expected answer in bench/tasks.yml against what Rails itself produced, without rails-agent-kit's
# parsers: expected.json (read from the booted app), the saved `bin/rails routes --expanded` output, and
# db/schema.rb as Rails dumped it.
class BenchTasksTest < Minitest::Test
  include BenchHelpers

  def test_tasks_load_with_unique_ids_and_known_apps
    assert_operator tasks.size, :>=, 20
    assert_equal tasks.size, tasks.map(&:id).uniq.size
    tasks.each do |task|
      assert File.directory?(File.join(PassK::CORPUS_DIR, task.app)), "#{task.id}: no corpus app #{task.app}"
      assert task.id.start_with?("#{task.app}/"), "#{task.id} should start with its app"
    end
  end

  def test_every_corpus_app_has_tasks
    apps = Dir[File.join(PassK::CORPUS_DIR, "*")].map { |dir| File.basename(dir) }
    assert_equal apps.sort, tasks.map(&:app).uniq.sort
  end

  def test_every_kind_is_asked
    assert_equal PassK::Task::KINDS.sort, tasks.map(&:kind).uniq.sort
  end

  def test_questions_name_the_answer_format
    tasks.each do |task|
      assert_includes task.question, "Answer with {", task.id
      task.params.each_value { |value| assert_includes task.question, value.to_s, task.id }
    end
  end

  def test_unknown_kinds_and_duplicate_ids_are_rejected
    assert_raises(ArgumentError) do
      PassK::Task.new("id" => "x", "app" => "y", "kind" => "guess", "expected" => {})
    end
    Dir.mktmpdir do |dir|
      path = File.join(dir, "tasks.yml")
      entry = "- { id: a, app: b, kind: route_count, expected: { count: 1 } }\n"
      File.write(path, entry * 2)
      assert_raises(ArgumentError) { PassK::Task.load(path) }
    end
  end

  def test_expected_answers_match_the_corpus
    tasks.each do |task|
      assert_equal task.expected, ground_truth(task), "#{task.id}: expected answer does not match the corpus"
    end
  end

  private

  def ground_truth(task)
    dir = File.join(PassK::CORPUS_DIR, task.app)
    expected = JSON.parse(File.read(File.join(dir, "expected.json")))
    case task.kind
    when "column_count" then { "count" => expected.dig("schema", "tables", task.params["table"]) }
    when "table_count" then { "count" => expected.dig("schema", "tables").size }
    when "route_count" then { "count" => expected.dig("routes", "routes") }
    when "route_action" then { "controller_action" => route(dir, task)["Controller#Action"] }
    when "route_name" then { "name" => route(dir, task)["Prefix"] }
    when "foreign_keys_to" then { "tables" => foreign_keys_to(dir, task.params["table"]) }
    when "column_type" then { "type" => column_type(dir, task.params["table"], task.params["column"]) }
    end
  end

  # The one route block in the app's own routes (not an engine's) with this verb and path.
  def route(dir, task)
    app_routes = File.read(File.join(dir, "routes_expanded.txt")).split(/^\[ Routes for (?!application)/).first
    blocks = app_routes.split(/^--\[ Route \d+ \]-+\n/).drop(1).map do |block|
      block.lines.grep(/\|/).to_h { |line| line.split("|", 2).map(&:strip) }
    end
    matches = blocks.select do |b|
      b["Verb"] == task.params["verb"] && b["URI"].delete_suffix("(.:format)") == task.params["path"]
    end
    assert_equal 1, matches.size, "#{task.id}: #{matches.size} routes match"
    matches.first
  end

  def foreign_keys_to(dir, table)
    File.read(File.join(dir, "schema.rb")).scan(/^\s*add_foreign_key "([^"]+)", "([^"]+)"/)
        .select { |_from, to| to.delete_prefix("public.") == table }
        .map { |from, _to| from.delete_prefix("public.") }.sort
  end

  def column_type(dir, table, column)
    schema = File.read(File.join(dir, "schema.rb"))
    body = schema[/^\s*create_table "(?:public\.)?#{Regexp.escape(table)}".*?^\s*end$/m]
    body[/^\s*t\.(\w+) "#{Regexp.escape(column)}"/, 1]
  end
end
