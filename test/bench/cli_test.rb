# frozen_string_literal: true

require_relative "bench_helper"
require "open3"

# Only the paths that stop before any model call: help and bad arguments.
class BenchCliTest < Minitest::Test
  SCRIPT = File.expand_path("../../script/bench", __dir__)

  def bench(*args)
    Open3.capture3(RbConfig.ruby, SCRIPT, *args)
  end

  def test_help_lists_the_options
    out, _err, status = bench("--help")
    assert status.success?
    %w[--model --effort --trials --k --condition --tasks --jobs --max-turns --out].each do |option|
      assert_includes out, option
    end
  end

  def test_bad_arguments_exit_before_any_model_call
    [
      ["--trials", "0"],
      ["--trials", "3", "--k", "5"],
      ["--tasks", "no-such-task"],
      ["--condition", "guess"],
      ["--bogus"]
    ].each do |args|
      _out, err, status = bench(*args)
      assert_equal 64, status.exitstatus, "#{args.join(' ')}: #{err}"
    end
  end
end
