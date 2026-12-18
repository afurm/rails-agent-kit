# frozen_string_literal: true

require "json"
require "io/wait"
require "open3"
require "rbconfig"

module PassK
  # The `tools` condition: rails-agent-kit's own MCP server, started from exe/rails-agent-kit and driven over
  # stdio JSON-RPC exactly as an MCP client would. Each trial gets its own server process.
  class McpTools
    EXE = File.expand_path("../../exe/rails-agent-kit", __dir__)
    PROTOCOL_VERSION = "2025-06-18"
    TIMEOUT = 60

    class Error < StandardError; end

    attr_reader :instructions, :definitions

    def initialize(root, routes_file: Workspace::ROUTES_FILE, timeout: TIMEOUT)
      @timeout = timeout
      @next_id = 0
      @stdin, @stdout, @stderr, @thread = Open3.popen3(RbConfig.ruby, EXE, "--root", root, "--routes-file", routes_file)
      @stderr_reader = Thread.new { @stderr.read }
      start
    rescue StandardError
      close
      raise
    end

    def call(name, input)
      result = request("tools/call", name: name, arguments: input || {})
      text = Array(result[:content]).select { |block| block[:type] == "text" }.map { |block| block[:text] }.join("\n")
      [text, result[:isError] == true]
    end

    def close
      @stdin&.close unless @stdin&.closed?
      @thread&.join(5) || (@thread && Process.kill("TERM", @thread.pid))
      @stderr_reader&.join(1)
    rescue Errno::ESRCH
      nil
    end

    private

    def start
      init = request("initialize", protocolVersion: PROTOCOL_VERSION, capabilities: {},
                                   clientInfo: { name: "rails-agent-kit-bench", version: "1" })
      @instructions = init[:instructions].to_s
      notify("notifications/initialized")
      @definitions = request("tools/list")[:tools].map do |tool|
        { name: tool[:name], description: tool[:description].to_s, input_schema: tool[:inputSchema] }
      end
    end

    def notify(method)
      write(jsonrpc: "2.0", method: method)
    end

    def request(method, params = nil)
      id = (@next_id += 1)
      write({ jsonrpc: "2.0", id: id, method: method, params: params }.compact)
      response = read_response(id)
      raise Error, "#{method} failed: #{response[:error][:message]}" if response[:error]

      response[:result]
    end

    def write(message)
      @stdin.puts(JSON.generate(message))
      @stdin.flush
    end

    def read_response(id)
      loop do
        raise Error, "the MCP server did not answer within #{@timeout}s" unless @stdout.wait_readable(@timeout)

        line = @stdout.gets
        raise Error, "the MCP server exited: #{@stderr_reader.value.to_s.strip}" if line.nil?

        message = JSON.parse(line, symbolize_names: true)
        return message if message[:id] == id
      end
    end
  end
end
