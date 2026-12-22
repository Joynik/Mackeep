# frozen_string_literal: true

require "json"
require "open3"

module RetryRelease
  MESSAGE = "The job was not acquired by Runner of type hosted even after multiple attempts"

  def self.api(path, method = "GET")
    output, status = Open3.capture2("gh", "api", "--method", method, "repos/{owner}/{repo}/#{path}")
    abort "GitHub API failed for #{path}" unless status.success?
    JSON.parse(output) unless output.empty?
  end

  def self.unassigned?(job, get)
    return false unless %w[failure cancelled].include?(job["conclusion"])
    return false unless job["runner_name"].to_s.empty? && job["steps"] == []

    messages = get.call("check-runs/#{Integer(job.fetch('id'))}/annotations").map { |a| a.fetch("message") }
    messages.include?(MESSAGE) && messages.none? { |m| m.match?(/cancel+ed by/i) }
  end

  def self.retry_path(run, get, wait)
    return unless run["event"] == "push" && run["path"] == ".github/workflows/release.yaml"
    return unless run["head_branch"].to_s.match?(/\A\d+\.\d+\.\d+\z/)
    return unless run["conclusion"] == "failure" && (1..3).cover?(run["run_attempt"])

    path = "actions/runs/#{Integer(run.fetch('id'))}"
    result = get.call("#{path}/attempts/#{run['run_attempt']}/jobs?per_page=100")
    jobs = result.fetch("jobs")
    return unless jobs.size == result.fetch("total_count")
    failed = jobs.reject { |job| %w[success skipped].include?(job["conclusion"]) }
    return if failed.empty? || !failed.all? { |job| unassigned?(job, get) }

    wait.call(300)
    current = get.call(path)
    return unless current["status"] == "completed" && current["conclusion"] == "failure"
    return unless current["run_attempt"] == run["run_attempt"]

    "#{path}/rerun-failed-jobs"
  end
end

if $PROGRAM_NAME == __FILE__
  run = JSON.parse(File.read(ENV.fetch("GITHUB_EVENT_PATH"))).fetch("workflow_run")
  path = RetryRelease.retry_path(run, RetryRelease.method(:api), method(:sleep))
  if path
    RetryRelease.api(path, "POST")
    puts "Requested another attempt for failed jobs."
  else
    puts "No eligible runner allocation failure."
  end
end
