# frozen_string_literal: true

require "json"

module PassK
  # Grades an agent's final reply against a task's expected answer. Deterministic: no model judges another.
  #
  # The reply must end with a line `ANSWER: {...}`. The last such line counts. Strings compare without case or
  # surrounding space, a leading `public.` schema is dropped from table names, lists compare as sets, and a
  # count may be an integer or a string of digits.
  module Grader
    Grade = Struct.new(:pass, :answer, :error, keyword_init: true)

    ANSWER_LINE = /^\s*ANSWER:\s*(.+?)\s*$/

    module_function

    def grade(task, text)
      raw = text.to_s.scan(ANSWER_LINE).flatten.last
      return Grade.new(pass: false, error: "no ANSWER line") unless raw

      answer = parse(raw)
      return Grade.new(pass: false, error: "ANSWER is not a JSON object") unless answer.is_a?(Hash)

      Grade.new(pass: match?(task.expected, answer), answer: answer)
    end

    def parse(raw)
      JSON.parse(raw.delete_prefix("`").delete_suffix("`"))
    rescue JSON::ParserError
      nil
    end

    def match?(expected, answer)
      expected.all? { |key, value| answer.key?(key) && normalize(value) == normalize(answer[key]) }
    end

    def normalize(value)
      case value
      when Integer then value
      when String then value.match?(/\A\s*\d+\s*\z/) ? value.to_i : value.strip.downcase.delete_prefix("public.")
      when Array then value.map { |item| normalize(item) }.sort_by(&:to_s)
      else value
      end
    end
  end
end
