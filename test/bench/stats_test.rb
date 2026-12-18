# frozen_string_literal: true

require_relative "bench_helper"

class BenchStatsTest < Minitest::Test
  def test_pass_hat_1_is_the_success_rate
    assert_in_delta 0.6, PassK::Stats.pass_hat_k(5, 3, 1)
  end

  def test_pass_hat_k_needs_k_successes
    assert_in_delta 1.0, PassK::Stats.pass_hat_k(5, 5, 5)
    assert_in_delta 0.4, PassK::Stats.pass_hat_k(5, 4, 3) # C(4,3) / C(5,3) = 4 / 10
    assert_in_delta 0.1, PassK::Stats.pass_hat_k(5, 3, 3) # 1 / 10
    assert_in_delta 0.0, PassK::Stats.pass_hat_k(5, 2, 3)
  end

  def test_k_outside_the_trials_is_an_error
    assert_raises(ArgumentError) { PassK::Stats.pass_hat_k(3, 3, 4) }
    assert_raises(ArgumentError) { PassK::Stats.pass_hat_k(3, 3, 0) }
  end

  def test_mean_skips_tasks_with_too_few_trials
    assert_in_delta 0.7, PassK::Stats.mean_pass_hat_k([[5, 5], [5, 2]], 1)
    assert_in_delta 1.0, PassK::Stats.mean_pass_hat_k([[5, 5], [2, 2]], 3)
    assert_nil PassK::Stats.mean_pass_hat_k([[2, 2]], 3)
  end
end
