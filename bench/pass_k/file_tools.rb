# frozen_string_literal: true

module PassK
  # The `files` condition, the baseline without rails-agent-kit: the agent can list and read the app's files,
  # as an agent would cat db/schema.rb and run `bin/rails routes --expanded` itself. Reads stay inside the app.
  class FileTools
    MAX_BYTES = 256 * 1024

    DEFINITIONS = [
      {
        name: "list_files",
        description: "List every file in the Rails app, as paths relative to the app root.",
        input_schema: { type: "object", properties: {} }
      },
      {
        name: "read_file",
        description: "Read a file of the Rails app.",
        input_schema: {
          type: "object",
          properties: { path: { type: "string", description: "Path relative to the app root, e.g. db/schema.rb." } },
          required: ["path"]
        }
      }
    ].freeze

    attr_reader :root

    def initialize(root)
      @root = File.realpath(root)
    end

    def instructions
      "Files of the Rails app at #{root}. #{Workspace::ROUTES_FILE} holds the output of " \
        "`bin/rails routes --expanded` for this app."
    end

    def definitions
      DEFINITIONS
    end

    def call(name, input)
      case name
      when "list_files" then [list_files, false]
      when "read_file" then read_file((input || {})[:path] || (input || {})["path"])
      else ["Unknown tool #{name}.", true]
      end
    end

    def close; end

    private

    def list_files
      Dir.glob("**/*", base: root).select { |path| File.file?(File.join(root, path)) }.sort.join("\n")
    end

    def read_file(path)
      return ["Pass path, relative to the app root.", true] if path.to_s.strip.empty?

      full = File.expand_path(path, root)
      return ["#{path} is outside the app.", true] unless full.start_with?("#{root}/")
      return ["#{path} is not a file.", true] unless File.file?(full)
      return ["#{path} is outside the app.", true] unless File.realpath(full).start_with?("#{root}/")

      text = File.read(full, MAX_BYTES + 1)
      return [text, false] if text.bytesize <= MAX_BYTES

      ["#{text.byteslice(0, MAX_BYTES)}\n[truncated at #{MAX_BYTES} bytes]", false]
    end
  end
end
