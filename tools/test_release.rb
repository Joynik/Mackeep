# frozen_string_literal: true

require "yaml"

Dir.chdir(File.expand_path("..", __dir__))
path = ".github/workflows/release.yaml"
abort "Unexpected workflow" unless Dir[".github/workflows/*.{yaml,yml}"] == [path]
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
  "desktop-unit" => ["quality"],
  "library" => %w[python desktop-unit],
  "build" => ["library"],
  "desktop" => ["build"],
  "release" => ["desktop"],
  "homebrew" => ["release"]
}
abort "Unexpected release jobs" unless jobs.keys.sort == dependencies.keys.sort
dependencies.each do |name, expected|
  job = jobs.fetch(name)
  abort "Wrong dependencies for #{name}" unless Array(job["needs"]).sort == expected.sort
  guard = "github.event.created && !github.event.deleted" if name == "quality"
  abort "Unexpected condition for #{name}" unless job["if"] == guard
  abort "#{name} must stop on failure" if job["continue-on-error"]
end

matrix = jobs.fetch("python").fetch("strategy").fetch("matrix").fetch("include")
abort "Missing installation targets" unless matrix.map { |row| row.fetch("os") }.uniq.size == 7
abort "Missing Python tests" unless matrix.count { |row| row["pytest"] } == 3
puts "Release workflow checks passed"
