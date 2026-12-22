# frozen_string_literal: true

require "json"
require "open3"

module RetryRelease
  MESSAGE = "The job was not acquired by Runner of type hosted even after multiple attempts"

  def self.api(path, method = "GET", *args)
    output, status = Open3.capture2("gh", "api", "--method", method, "repos/{owner}/{repo}/#{path}", *args)
    abort "GitHub API failed for #{path}" unless status.success?
    JSON.parse(output) unless output.empty?
  end

  def self.unassigned?(job, get)
    return false unless %w[failure cancelled].include?(job["conclusion"])
    return false unless job["runner_name"].to_s.empty? && job["steps"] == []

    messages = get.call("check-runs/#{Integer(job.fetch('id'))}/annotations").map { |a| a.fetch("message") }
    messages.include?(MESSAGE) && messages.none? { |m| m.match?(/cancel+ed by/i) }
  end

  def self.eligible?(run, get, checking: false)
    return unless run["event"] == "push" && run["path"] == ".github/workflows/release.yaml"
    return unless run["head_branch"].to_s.match?(/\A\d+\.\d+\.\d+\z/)
    return unless (1..3).cover?(run["run_attempt"])
    if checking
      return unless run["status"] == "in_progress"
    else
      return unless run["status"] == "completed" && run["conclusion"] == "failure"
    end

    path = "actions/runs/#{Integer(run.fetch('id'))}"
    result = get.call("#{path}/attempts/#{run['run_attempt']}/jobs?per_page=100")
    jobs = result.fetch("jobs")
    return unless jobs.size == result.fetch("total_count")
    if checking
      jobs = jobs.reject { |job| job["name"] == "Check · Runner availability" && job["status"] == "in_progress" }
    end
    failed = jobs.reject { |job| %w[success skipped].include?(job["conclusion"]) }
    !failed.empty? && failed.all? { |job| unassigned?(job, get) }
  end

  def self.retry_path(run, get, wait)
    return unless run["status"] == "in_progress" || eligible?(run, get)

    path = "actions/runs/#{Integer(run.fetch('id'))}"
    wait.call(300)
    current = get.call(path)
    return unless current["run_attempt"] == run["run_attempt"] && eligible?(current, get)

    "#{path}/rerun-failed-jobs"
  end
end

if $PROGRAM_NAME == __FILE__
  id = Integer(ENV.fetch("RELEASE_ID"))
  attempt = Integer(ENV.fetch("ATTEMPT"))
  get = RetryRelease.method(:api)
  run = get.call("actions/runs/#{id}")
  exit unless run["run_attempt"] == attempt

  case ARGV.fetch(0)
  when "dispatch"
    exit unless RetryRelease.eligible?(run, get, checking: true)

    RetryRelease.api("actions/workflows/retry.yaml/dispatches", "POST",
                     "-f", "ref=master", "-f", "inputs[release_id]=#{id}", "-f", "inputs[attempt]=#{attempt}")
  when "retry"
    # The dispatch can arrive before the final Release job has exited.
    path = RetryRelease.retry_path(run, get, method(:sleep))
    RetryRelease.api(path, "POST") if path
  end
end
