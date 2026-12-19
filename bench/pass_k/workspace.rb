# frozen_string_literal: true

require "fileutils"
require "tmpdir"

module PassK
  # Lays out each corpus app the way a real app looks to rails-agent-kit: db/schema.rb, plus the saved
  # `bin/rails routes --expanded` output as routes_expanded.txt, so routes never need a booted app.
  class Workspace
    ROUTES_FILE = "routes_expanded.txt"

    def initialize(corpus_dir)
      @corpus_dir = corpus_dir
      @root = nil
      @apps = {}
      @lock = Mutex.new
    end

    def path(app)
      @lock.synchronize { @apps[app] ||= build(app) }
    end

    def close
      FileUtils.rm_rf(@root) if @root
      @root = nil
      @apps.clear
    end

    private

    def build(app)
      source = File.join(@corpus_dir, app)
      raise ArgumentError, "no corpus app #{app} in #{@corpus_dir}" unless File.directory?(source)

      @root ||= Dir.mktmpdir("rails-agent-kit-bench")
      dir = File.join(@root, app)
      FileUtils.mkdir_p(File.join(dir, "db"))
      FileUtils.cp(File.join(source, "schema.rb"), File.join(dir, "db", "schema.rb"))
      FileUtils.cp(File.join(source, ROUTES_FILE), File.join(dir, ROUTES_FILE))
      dir
    end
  end
end
