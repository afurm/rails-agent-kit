# frozen_string_literal: true

module PassK
  # Runs every task `trials` times under each condition and grades each trial. Trials are independent: each
  # gets a fresh conversation and, for `tools`, its own MCP server process. `jobs` trials run at once.
  class Runner
    BACKENDS = {
      "tools" => ->(root) { McpTools.new(root) },
      "files" => ->(root) { FileTools.new(root) }
    }.freeze

    CONDITIONS = BACKENDS.keys.freeze

    attr_reader :records

    def initialize(tasks:, conditions:, trials:, agent:, corpus_dir:, jobs: 1, log: $stdout)
      unknown = conditions - CONDITIONS
      raise ArgumentError, "unknown condition(s): #{unknown.join(', ')}" if unknown.any?
      raise ArgumentError, "trials must be at least 1" if trials < 1

      @tasks = tasks
      @conditions = conditions
      @trials = trials
      @agent = agent
      @jobs = jobs.clamp(1, 64)
      @log = log
      @workspace = Workspace.new(corpus_dir)
      @records = []
      @lock = Mutex.new
      @abort = nil
    end

    # Returns the graded trials. Raises Abort if the run had to stop; #records then holds what finished.
    def call
      @tasks.map(&:app).uniq.each { |app| @workspace.path(app) }
      queue = Queue.new
      work.each { |item| queue << item }
      queue.close
      Array.new(@jobs) { Thread.new { work_off(queue) } }.each(&:join)
      raise Abort, @abort if @abort

      @records
    ensure
      @workspace.close
      @records.sort_by! { |r| [@conditions.index(r[:condition]), task_index(r[:task]), r[:trial]] }
    end

    private

    def work
      @conditions.product(@tasks, (1..@trials).to_a).map do |condition, task, trial|
        { condition: condition, task: task, trial: trial }
      end
    end

    def work_off(queue)
      while (item = queue.pop)
        break if @abort

        record = run_trial(item)
        @lock.synchronize do
          @records << record
          @log.puts(progress(item, record))
        end
      end
    rescue Abort => e
      @lock.synchronize { @abort ||= e.message }
    end

    def run_trial(item)
      task = item[:task]
      result = with_tools(item[:condition], task.app) do |tools|
        @agent.run(question: task.question, tools: tools)
      end
      record(item, result)
    end

    def with_tools(condition, app)
      tools = BACKENDS.fetch(condition).call(@workspace.path(app))
      yield tools
    rescue McpTools::Error => e
      Agent::Result.new(status: :error, error: "MCP server: #{e.message}", tool_calls: [], usage: {}, turns: 0,
                        seconds: 0)
    ensure
      tools&.close
    end

    def record(item, result)
      graded = result.status == :answered ? Grader.grade(item[:task], result.text) : nil
      {
        condition: item[:condition], task: item[:task].id, app: item[:task].app, trial: item[:trial],
        status: result.status, pass: graded&.pass || false, answer: graded&.answer,
        grade_error: graded&.error, error: result.error, text: result.text, tool_calls: result.tool_calls,
        turns: result.turns, usage: result.usage, seconds: result.seconds
      }
    end

    # Called under @lock, so @records.size counts the finished trials.
    def progress(item, record)
      total = @conditions.size * @tasks.size * @trials
      outcome = record[:status] == :answered ? (record[:pass] ? "pass" : "fail") : record[:status].to_s
      "[#{@records.size.to_s.rjust(total.to_s.size)}/#{total}] #{item[:condition].ljust(5)} #{item[:task].id} " \
        "##{item[:trial]} #{outcome}, #{record[:tool_calls].size} tool call(s), #{record[:seconds]}s"
    end

    def task_index(id)
      @task_index ||= @tasks.each_with_index.to_h { |task, index| [task.id, index] }
      @task_index.fetch(id)
    end
  end
end
