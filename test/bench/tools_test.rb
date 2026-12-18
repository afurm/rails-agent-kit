# frozen_string_literal: true

require_relative "bench_helper"
require "json"

class BenchToolsTest < Minitest::Test
  def setup
    @workspace = PassK::Workspace.new(PassK::CORPUS_DIR)
    @root = @workspace.path("rails-8.1-sqlite3")
  end

  def teardown
    @workspace.close
  end

  def test_workspace_lays_out_the_app_like_a_rails_app
    assert File.file?(File.join(@root, "db", "schema.rb"))
    assert File.file?(File.join(@root, "routes_expanded.txt"))
    assert_same @root, @workspace.path("rails-8.1-sqlite3")
    assert_raises(ArgumentError) { @workspace.path("rails-1.0-nothing") }
  end

  def test_workspace_close_removes_the_copies
    @workspace.close
    refute File.exist?(@root)
  end

  def test_mcp_tools_talk_to_the_real_server
    tools = PassK::McpTools.new(@root)
    assert_equal %w[rails_project_info rails_routes rails_schema], tools.definitions.map { |d| d[:name] }.sort
    assert(tools.definitions.all? { |d| d[:input_schema][:type] == "object" })
    assert_includes tools.instructions, "Ground truth"

    text, error = tools.call("rails_schema", { table: "order_items" })
    refute error
    assert_equal 3, JSON.parse(text)["tables"].first["columns"].size

    text, error = tools.call("rails_routes", { filter: "sign_in" })
    refute error
    routes = JSON.parse(text)
    assert_equal "routes_expanded.txt", routes["source"]
    assert_equal 73, routes["total"]
  ensure
    tools&.close
  end

  def test_mcp_tool_errors_come_back_as_errors
    tools = PassK::McpTools.new(@root)
    _text, error = tools.call("rails_schema", { table: "no_such_table" })
    assert error
  ensure
    tools&.close
  end

  def test_file_tools_list_and_read_the_app
    tools = PassK::FileTools.new(@root)
    assert_equal %w[list_files read_file], tools.definitions.map { |d| d[:name] }
    assert_includes tools.instructions, "bin/rails routes --expanded"

    assert_equal ["db/schema.rb\nroutes_expanded.txt", false], tools.call("list_files", {})
    text, error = tools.call("read_file", { path: "db/schema.rb" })
    refute error
    assert_includes text, 'create_table "order_items"'
    assert_equal false, tools.call("read_file", { "path" => "./routes_expanded.txt" }).last
  end

  def test_file_tools_stay_inside_the_app
    tools = PassK::FileTools.new(@root)
    File.write(File.join(File.dirname(@root), "outside.txt"), "not part of the app")
    File.symlink("/etc/hosts", File.join(@root, "hosts"))

    ["../outside.txt", "/etc/hosts", "hosts", "db", "missing.rb", ""].each do |path|
      text, error = tools.call("read_file", { path: path })
      assert error, "#{path.inspect} should be refused, got #{text[0, 40].inspect}"
    end
    assert tools.call("rm_rf", {}).last
    assert_equal false, tools.call("read_file", { path: "../rails-8.1-sqlite3/db/schema.rb" }).last
  end
end
