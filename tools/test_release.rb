# frozen_string_literal: true

require "yaml"

Dir.chdir(File.expand_path("..", __dir__))
path = ".github/workflows/release.yaml"
retry_path = ".github/workflows/retry.yaml"
abort "Unexpected workflow" unless Dir[".github/workflows/*.{yaml,yml}"].sort == [path, retry_path]
retry_workflow = YAML.load_file(retry_path)
trigger = retry_workflow.fetch("on") { retry_workflow.fetch(true) }
abort "Unexpected Retry trigger" unless trigger == {
  "workflow_dispatch" => { "inputs" => {
    "release_id" => { "required" => true, "type" => "string" },
    "attempt" => { "required" => true, "type" => "string" }
  } }
}
require_relative "test_retry_release"
workflow = YAML.load_file(path)
# YAML 1.1 readers treat the unquoted key 'on' as true.
events = workflow.fetch("on") { workflow.fetch(true) }
abort "Only version tags may trigger Release" unless events == {
  "push" => { "tags" => ["[0-9]+.[0-9]+.[0-9]+"] }
}

jobs = workflow.fetch("jobs")
dependencies = {
  "quality" => [],
  "python" => ["quality"],
  "desktop-unit" => ["build"],
  "library" => %w[python desktop-unit],
  "build" => ["quality"],
  "desktop" => ["library"],
  "release" => ["desktop"],
  "homebrew" => ["release"]
}
dependencies["allocation"] = dependencies.keys
abort "Unexpected release jobs" unless jobs.keys.sort == dependencies.keys.sort
dependencies.each do |name, expected|
  job = jobs.fetch(name)
  abort "Wrong dependencies for #{name}" unless Array(job["needs"]).sort == expected.sort
  guard = "github.event.created && !github.event.deleted" if name == "quality"
  if name == "allocation"
    guard = "always() && github.event.created && fromJSON(github.run_attempt) <= 3 && " \
            "needs.homebrew.result != 'success'"
    abort "Unexpected allocation job name" unless job["name"] == "Check · Runner availability"
  end
  abort "Unexpected condition for #{name}" unless job["if"] == guard
  abort "#{name} must stop on failure" if job["continue-on-error"]
end

matrix = jobs.fetch("python").fetch("strategy").fetch("matrix").fetch("include")
install_targets = matrix.map { |row| row.fetch("os") }
abort "Unexpected installation targets" unless install_targets.sort == %w[macos-15 ubuntu-24.04 ubuntu-24.04-arm]
pytest = matrix.select { |row| row["pytest"] }.map { |row| row.fetch("os") }
abort "Unexpected Python test targets" unless pytest.sort == %w[macos-15 ubuntu-24.04]
build = jobs.fetch("build")
targets = build.fetch("strategy").fetch("matrix").fetch("include")
mac = targets.select { |row| row.fetch("os").start_with?("macos-") }
abort "Expected one macOS CLI build" unless mac.size == 1 && mac.first["suffix"] == "macos-arm64"
builders = jobs.values.flat_map { |job| job.fetch("steps") }.select do |step|
  step["run"].to_s.match?(/make binary/)
end
abort "CLI must be built once per target" unless builders.size == 1 && build["steps"].include?(builders.first)

consumers = %w[desktop-unit desktop].map do |name|
  steps = jobs.fetch(name).fetch("steps")
  download = steps.index { |step| step["uses"].to_s.start_with?("actions/download-artifact@") }
  abort "Missing CLI download for #{name}" unless download
  source = steps[download].fetch("with")
  abort "Wrong CLI archive" unless source == { "name" => "mackeep-cli-macos-arm64", "path" => "dist-bin" }
  extract = steps.fetch(download + 1).fetch("run")
  abort "Missing CLI extraction" unless extract.include?('mackeep-cli-$GITHUB_REF_NAME-macos-arm64.tar.gz')
  extract
end
abort "Desktop must reuse the tested CLI" unless consumers.uniq.size == 1
abort "Packaging must skip CLI compilation" unless jobs["desktop"]["steps"].any? do |step|
  step["run"] == "make package MACKEEP_PREBUILT_CLI=1"
end
puts "Release workflow checks passed"
