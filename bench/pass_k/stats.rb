# frozen_string_literal: true

module PassK
  # pass@1 and pass^k over repeated trials of the same tasks.
  #
  # pass^k is the chance that an agent solves a task in all of k independent trials. For a task tried n times
  # with c successes, the unbiased estimate is C(c, k) / C(n, k) (as in tau-bench); the benchmark reports its
  # mean over tasks. pass^1 is pass@1, the plain success rate.
  module Stats
    module_function

    def pass_hat_k(trials, successes, k)
      raise ArgumentError, "k must be between 1 and #{trials}" unless k.between?(1, trials)
      return 0.0 if successes < k

      choose(successes, k).fdiv(choose(trials, k))
    end

    def choose(n, k)
      (1..k).reduce(1) { |acc, i| acc * (n - k + i) / i }
    end

    # counts: [[trials, successes], ...], one pair per task. Tasks with fewer than k trials are left out.
    # Returns nil when no task has k trials.
    def mean_pass_hat_k(counts, k)
      values = counts.select { |n, _| n >= k }.map { |n, c| pass_hat_k(n, c, k) }
      values.empty? ? nil : values.sum / values.size
    end
  end
end
