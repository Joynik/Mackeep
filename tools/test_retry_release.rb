# frozen_string_literal: true

require_relative "retry_release"

run = {
  "event" => "push", "path" => ".github/workflows/release.yaml", "head_branch" => "0.31.3",
  "conclusion" => "failure", "status" => "completed", "id" => 42, "run_attempt" => 1
}
job = { "id" => 17, "conclusion" => "cancelled", "runner_name" => "", "steps" => [] }
message = "The job was not acquired by Runner of type hosted even after multiple attempts"

def simulate(run, jobs, message, current = run)
  waits = []
  responses = {
    "actions/runs/42/attempts/#{run['run_attempt']}/jobs?per_page=100" =>
      { "jobs" => jobs, "total_count" => jobs.size },
    "check-runs/17/annotations" => [{ "message" => message }],
    "actions/runs/42" => current
  }
  path = RetryRelease.retry_path(run, responses.method(:fetch), ->(seconds) { waits << seconds })
  [path, waits]
end

[1, 2, 3].each do |attempt|
  jobs = [job, { "conclusion" => "success" }, { "conclusion" => "skipped" }]
  result = simulate(run.merge("run_attempt" => attempt), jobs, message)
  abort "Expected delayed retry" unless result == ["actions/runs/42/rerun-failed-jobs", [300]]
end

[
  [run.merge("run_attempt" => 4), [job], message],
  [run.merge("conclusion" => "cancelled"), [job], message],
  [run.merge("conclusion" => nil, "status" => "queued"), [job], message],
  [run.merge("head_branch" => "master"), [job], message],
  [run, [job], "The run was canceled by @user."],
  [run, [job], "Internal server error."],
  [run, [job, job.merge("conclusion" => "failure", "steps" => [{}])], message],
  [run, [job.merge("runner_name" => "macOS")], message]
].each do |args|
  abort "Unexpected retry" unless simulate(*args) == [nil, []]
end
stale = simulate(run, [job], message, run.merge("run_attempt" => 2))
abort "Duplicate retry" unless stale == [nil, [300]]

active = run.merge("status" => "in_progress", "conclusion" => nil)
checker = { "name" => "Check · Runner availability", "status" => "in_progress" }
responses = {
  "actions/runs/42/attempts/1/jobs?per_page=100" => { "jobs" => [checker, job], "total_count" => 2 },
  "check-runs/17/annotations" => [{ "message" => message }]
}
get = responses.method(:fetch)
abort "Missing dispatch" unless RetryRelease.eligible?(active, get, checking: true)
abort "Retry started too early" unless simulate(active, [job], message, run) ==
                                       ["actions/runs/42/rerun-failed-jobs", [300]]
abort "Retry after success" unless simulate(active, [job], message, run.merge("conclusion" => "success")) == [nil, [300]]
job["conclusion"] = "success"
abort "Dispatch after success" if RetryRelease.eligible?(active, get, checking: true)
job.merge!("conclusion" => "failure", "steps" => [{}])
abort "Dispatch after test failure" if RetryRelease.eligible?(active, get, checking: true)

# 0.31.4: the first job received no runner and every downstream job was skipped.
unassigned = { "id" => 17, "conclusion" => "cancelled", "runner_name" => "", "steps" => [] }
jobs = [unassigned, *Array.new(7) { { "conclusion" => "skipped" } }, checker]
responses["actions/runs/42/attempts/1/jobs?per_page=100"] = { "jobs" => jobs, "total_count" => jobs.size }
abort "Skipped dependencies blocked dispatch" unless RetryRelease.eligible?(active, get, checking: true)
responses["check-runs/17/annotations"] << { "message" => "The run was canceled by @user." }
abort "Manual cancellation dispatched Retry" if RetryRelease.eligible?(active, get, checking: true)
