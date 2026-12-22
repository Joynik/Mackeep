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
