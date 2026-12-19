---
title: Benchmark
nav_order: 9
---

# The pass^k benchmark

An agent that answers a question about your app correctly once may still answer it wrongly the next time.
The benchmark measures how often an agent answers the **same** question correctly **k times in a row**, with
rails-agent-kit's tools and without them.

It lives in [`bench/`](https://github.com/afurm/rails-agent-kit/tree/main/bench) and
[`script/bench`](https://github.com/afurm/rails-agent-kit/blob/main/script/bench). It isn't part of the gem.

## What it measures

Each task is tried `n` times. If a task passes in `c` of those trials, the chance that it passes in all of
`k` independent trials is estimated as `C(c, k) / C(n, k)`, the estimator used by
[τ-bench](https://arxiv.org/abs/2406.12045). The report gives the mean over all tasks:

| Score | Meaning |
| --- | --- |
| pass@1 | The plain success rate (pass^1) |
| pass^3, pass^5 | The chance the agent gets a task right 3 or 5 times in a row |

pass^k falls quickly when an agent guesses. A task that is right in 4 of 5 trials scores 0.8 for pass@1 and
0.4 for pass^3.

## Tasks

[`bench/tasks.yml`](https://github.com/afurm/rails-agent-kit/blob/main/bench/tasks.yml) holds 24 questions,
four for each app in the [parser corpus](https://github.com/afurm/rails-agent-kit/tree/main/test/corpus):
Rails 7.2, 8.0 and 8.1, each on SQLite and PostgreSQL.

| Kind | Example |
| --- | --- |
| `column_count` | How many columns does `orders` have? (Some tables have no `id`, a uuid key or a composite key.) |
| `table_count` | How many tables does the schema define? |
| `route_count` | How many routes does `bin/rails routes --expanded` list, engines included? |
| `route_action` | Which controller#action handles `DELETE /accounts/sign_out`? |
| `route_name` | What is the name of the route `GET /admin/reports/:id`? |
| `foreign_keys_to` | Which tables have a foreign key to `accounts`? |
| `column_type` | What is the database type of `orders.metadata`? |

The expected answers come from Rails, never from rails-agent-kit's parsers:

- counts from each app's `expected.json`, read from the booted app;
- routes from the saved `bin/rails routes --expanded` output;
- foreign keys and column types from `db/schema.rb` as Rails dumped it.

`test/bench/tasks_test.rb` checks every expected answer against those files.

## Conditions

| Condition | What the agent gets |
| --- | --- |
| `tools` | rails-agent-kit's MCP server (`rails_project_info`, `rails_schema`, `rails_routes`), started from `exe/rails-agent-kit` and driven over stdio. Each trial gets its own server. |
| `files` | The baseline: `list_files` and `read_file` over the same app, which holds `db/schema.rb` and the saved routes output. This is what an agent without rails-agent-kit does: read the schema and run `bin/rails routes`. |

Each app is set up the way a real app looks to rails-agent-kit: `db/schema.rb` plus the routes output, passed
with `--routes-file`, so nothing boots Rails.

## Grading

The agent ends its reply with a line `ANSWER: {...}` in the format the question names, for example
`ANSWER: {"count": 12}`. No model grades another; the comparison is exact, with these allowances:

- strings compare without case or surrounding space;
- a leading `public.` schema is dropped from table names;
- lists compare as sets;
- a count may be a number or a string of digits.

A trial fails if the agent's answer is wrong or has no `ANSWER` line. It also fails if the model refuses, runs
out of tokens or uses up its turns (12 by default).

Some trials fail for reasons that say nothing about the agent: rate limits, overload, server errors and network
errors that outlast the SDK's retries. These are listed in the report and left out of the scores.

## Running it

Every trial is a real model call billed to your Anthropic account. A full run is 240 trials: 24 tasks × 5
trials × 2 conditions. Start small.

Sign in with Anthropic's CLI (`ant auth login`), or set `ANTHROPIC_API_KEY`. Then:

```sh
bundle install
bundle exec script/bench --trials 3 --tasks 6      # 36 trials
bundle exec script/bench                           # the full run
```

| Option | Default | |
| --- | --- | --- |
| `--model MODEL` | `claude-opus-5-5` | Model ID |
| `--effort LEVEL` | `medium` | `low`, `medium`, `high`, `xhigh`, `max`, or `none` to leave it out |
| `--trials N` | 5 | Trials per task and condition |
| `--k LIST` | 1, 3 and the trial count | Values of k to report |
| `--condition LIST` | `tools,files` | Run one condition or both |
| `--tasks LIST` | all | A number takes the first N tasks; otherwise comma-separated task ids |
| `--jobs N` | 4 | Trials run at the same time |
| `--max-turns N` | 12 | Model turns per trial before it counts as failed |
| `--out DIR` | `tmp/bench/<time>` | Where the results go |

The run stops early, keeping what finished, if no trial can succeed. That happens with missing or invalid
credentials, an unknown model, or a request the API rejects. No fallback model is used, so every answer comes
from the model you name.

## Reading the results

`--out` gets two files:

- **`report.md`:**
  - pass@1 and pass^k for each condition, with tool calls per trial and tokens used;
  - passes per task;
  - unstable tasks (right in some trials, wrong in others) with their wrong answers;
  - errors that were left out.
- **`results.json`:** every trial, with the reply, the answer, each tool call, the stop reason, tokens and time.

## Adding a task

Add an entry to `bench/tasks.yml` with an `id` (`<app>/<name>`), the corpus `app`, a `kind`, the kind's
parameters and the `expected` answer, then run `bundle exec rake test`. The task test fails if the answer
doesn't match the corpus. The tests never call a model: they drive the harness with a scripted client.
