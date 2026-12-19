# frozen_string_literal: true

# The pass^k benchmark for rails-agent-kit: how often an agent answers the same question about a Rails app
# correctly k times in a row, with rails-agent-kit's MCP tools and without them. Not part of the gem.
# Run it with script/bench; see docs/benchmark.md.
require_relative "pass_k/task"
require_relative "pass_k/grader"
require_relative "pass_k/stats"
require_relative "pass_k/workspace"
require_relative "pass_k/mcp_tools"
require_relative "pass_k/file_tools"
require_relative "pass_k/agent"
require_relative "pass_k/runner"
require_relative "pass_k/report"

module PassK
  TASKS_FILE = File.expand_path("tasks.yml", __dir__)
  CORPUS_DIR = File.expand_path("../test/corpus/apps", __dir__)
end
