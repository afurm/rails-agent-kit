# frozen_string_literal: true

require "yaml"

module PassK
  # One benchmark question about one corpus app, with its expected answer. Loaded from bench/tasks.yml.
  class Task
    COUNT = 'Answer with {"count": <integer>}.'

    FORMATS = {
      "column_count" => COUNT,
      "table_count" => COUNT,
      "route_count" => COUNT,
      "route_action" => 'Answer with {"controller_action": "<controller>#<action>"}.',
      "route_name" => 'Answer with {"name": "<route name>"}.',
      "foreign_keys_to" => 'Answer with {"tables": ["<table>", ...]}.',
      "column_type" => 'Answer with {"type": "<column type>"}.'
    }.freeze

    KINDS = FORMATS.keys.freeze

    attr_reader :id, :app, :kind, :params, :expected

    def self.load(path)
      entries = YAML.safe_load_file(path)
      raise ArgumentError, "#{path} must hold a list of tasks" unless entries.is_a?(Array)

      tasks = entries.map { |entry| new(entry) }
      duplicate = tasks.map(&:id).tally.find { |_, count| count > 1 }
      raise ArgumentError, "duplicate task id #{duplicate.first}" if duplicate

      tasks
    end

    def initialize(entry)
      @id = entry.fetch("id")
      @app = entry.fetch("app")
      @kind = entry.fetch("kind")
      raise ArgumentError, "#{@id}: unknown kind #{@kind.inspect}" unless KINDS.include?(@kind)

      @expected = entry.fetch("expected")
      @params = entry.except("id", "app", "kind", "expected")
    end

    def question
      "#{ask} #{FORMATS.fetch(kind)}"
    end

    private

    def ask
      case kind
      when "column_count"
        "How many columns does the `#{params['table']}` table have? Count every column, including the primary " \
          "key column(s) if the table has any."
      when "table_count"
        "How many tables does the database schema define? Count tables in every database schema, and leave out " \
          "Rails' own schema_migrations and ar_internal_metadata."
      when "route_count"
        "How many routes does `bin/rails routes --expanded` list for this app, counting the routes of mounted " \
          "engines too?"
      when "route_action"
        "Which controller#action handles `#{params['verb']} #{params['path']}`?"
      when "route_name"
        "What is the name (the URL helper prefix) of the route `#{params['verb']} #{params['path']}`?"
      when "foreign_keys_to"
        "Which tables have a foreign key constraint that references the `#{params['table']}` table?"
      when "column_type"
        "What is the database type of the column `#{params['table']}.#{params['column']}`?"
      end
    end
  end
end
