# frozen_string_literal: true

source "https://rubygems.org"

gemspec

gem "minitest", "~> 5.25"
gem "rake", "~> 13.0"

# Only for script/bench (the pass^k benchmark); the gem itself never loads it.
group :bench do
  gem "anthropic", "~> 2.22", require: false
end
