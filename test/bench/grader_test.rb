# frozen_string_literal: true

require_relative "bench_helper"

class BenchGraderTest < Minitest::Test
  include BenchHelpers

  def grade(task_id, text)
    PassK::Grader.grade(task(task_id), text)
  end

  def test_reads_the_last_answer_line
    text = "Looking at the schema...\nANSWER: {\"count\": 7}\nWait, plus the id.\nANSWER: {\"count\": 8}"
    result = grade("rails-7.2-sqlite3/orders-columns", text)
    assert result.pass
    assert_equal({ "count" => 8 }, result.answer)
  end

  def test_wrong_answer_fails
    result = grade("rails-7.2-sqlite3/orders-columns", "ANSWER: {\"count\": 7}")
    refute result.pass
    assert_nil result.error
  end

  def test_missing_or_broken_answer_fails_with_a_reason
    assert_equal "no ANSWER line", grade("rails-7.2-sqlite3/orders-columns", "It has 8 columns.").error
    assert_equal "ANSWER is not a JSON object", grade("rails-7.2-sqlite3/orders-columns", "ANSWER: 8").error
    assert_equal "ANSWER is not a JSON object", grade("rails-7.2-sqlite3/orders-columns", "ANSWER: {count: 8}").error
  end

  def test_tolerates_backticks_case_and_digit_strings
    assert grade("rails-7.2-sqlite3/orders-columns", "ANSWER: `{\"count\": \"8\"}`").pass
    assert grade("rails-7.2-postgresql/orders-metadata-type", "ANSWER: {\"type\": \"JSONB\"}").pass
  end

  def test_lists_compare_as_sets_without_the_public_schema
    assert grade("rails-8.1-postgresql/foreign-keys-to-accounts",
                 "ANSWER: {\"tables\": [\"public.posts\", \"orders\"]}").pass
    refute grade("rails-8.1-postgresql/foreign-keys-to-accounts", "ANSWER: {\"tables\": [\"orders\"]}").pass
  end

  def test_extra_keys_do_not_matter_but_the_expected_key_must_be_there
    assert grade("rails-7.2-sqlite3/sign-out-action",
                 "ANSWER: {\"controller_action\": \"devise/sessions#destroy\", \"verb\": \"DELETE\"}").pass
    refute grade("rails-7.2-sqlite3/sign-out-action", "ANSWER: {\"action\": \"devise/sessions#destroy\"}").pass
  end
end
