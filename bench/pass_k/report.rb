# frozen_string_literal: true

require "fileutils"
require "json"

module PassK
  # Scores graded trials and writes results.json (every trial) and report.md (the tables).
  # Trials with status :error (API or MCP failures) are listed but left out of the scores.
  class Report
    def initialize(records, tasks:, conditions:, ks:, meta: {})
      @records = records
      @tasks = tasks
      @conditions = conditions
      @ks = ks
      @meta = meta
    end

    def summary
      @summary ||= @conditions.to_h { |condition| [condition, condition_summary(condition)] }
    end

    def write(dir)
      FileUtils.mkdir_p(dir)
      File.write(File.join(dir, "results.json"), JSON.pretty_generate(meta: @meta, summary: summary, trials: @records))
      File.write(File.join(dir, "report.md"), markdown)
      dir
    end

    def markdown
      [header, scores_table, tasks_table, unstable_section, errors_section].compact.join("\n\n") + "\n"
    end

    def scores_table
      heads = ["Condition", *@ks.map { |k| k == 1 ? "pass@1" : "pass^#{k}" }, "Tool calls / trial", "Trials",
               "Errors", "Input tokens", "Output tokens"]
      rows = summary.map do |condition, s|
        [condition, *@ks.map { |k| score(s[:pass_hat_k][k]) }, s[:tool_calls_per_trial]&.round(1) || "-",
         s[:trials], s[:errors], s[:input_tokens], s[:output_tokens]]
      end
      table(heads, rows)
    end

    private

    def condition_summary(condition)
      records = @records.select { |r| r[:condition] == condition }
      graded = records.reject { |r| r[:status] == :error }
      counts = task_counts(condition).values
      {
        trials: graded.size,
        errors: records.size - graded.size,
        pass_hat_k: @ks.to_h { |k| [k, Stats.mean_pass_hat_k(counts, k)] },
        tool_calls_per_trial: mean(graded.map { |r| r[:tool_calls].size }),
        input_tokens: records.sum { |r| r[:usage][:input_tokens].to_i },
        output_tokens: records.sum { |r| r[:usage][:output_tokens].to_i }
      }
    end

    # task id => [trials, successes], counting graded trials only.
    def task_counts(condition)
      @tasks.to_h do |task|
        graded = @records.select { |r| r[:condition] == condition && r[:task] == task.id && r[:status] != :error }
        [task.id, [graded.size, graded.count { |r| r[:pass] }]]
      end
    end

    def header
      lines = ["# rails-agent-kit pass^k benchmark", ""]
      lines << @meta.map { |key, value| "#{key}: #{value}" }.join(" · ") unless @meta.empty?
      lines.join("\n").strip
    end

    def tasks_table
      counts = @conditions.to_h { |condition| [condition, task_counts(condition)] }
      rows = @tasks.map do |task|
        [task.id, *@conditions.map { |condition| counts[condition][task.id].then { |n, c| "#{c}/#{n}" } }]
      end
      "## Tasks (passed / graded trials)\n\n#{table(['Task', *@conditions], rows)}"
    end

    def unstable_section
      lines = @conditions.flat_map do |condition|
        task_counts(condition).filter_map do |id, (n, c)|
          next unless c.positive? && c < n

          "- #{condition} #{id}: #{c}/#{n}; wrong answers: #{wrong_answers(condition, id)}"
        end
      end
      return if lines.empty?

      "## Unstable tasks\n\nRight in some trials and wrong in others.\n\n#{lines.join("\n")}"
    end

    def wrong_answers(condition, id)
      @records.select { |r| r[:condition] == condition && r[:task] == id && r[:status] != :error && !r[:pass] }
              .map { |r| r[:answer] ? JSON.generate(r[:answer]) : (r[:grade_error] || r[:status]).to_s }
              .tally.map { |answer, times| times > 1 ? "#{answer} ×#{times}" : answer }.join(", ")
    end

    def errors_section
      errors = @records.select { |r| r[:status] == :error }
      return if errors.empty?

      lines = errors.map { |r| "- #{r[:condition]} #{r[:task]} ##{r[:trial]}: #{r[:error]}" }
      "## Errors (not scored)\n\n#{lines.join("\n")}"
    end

    def table(heads, rows)
      ["| #{heads.join(' | ')} |", "| #{heads.map { '---' }.join(' | ')} |",
       *rows.map { |row| "| #{row.join(' | ')} |" }].join("\n")
    end

    def score(value)
      value.nil? ? "-" : format("%.2f", value)
    end

    def mean(values)
      values.empty? ? nil : values.sum.fdiv(values.size)
    end
  end
end
