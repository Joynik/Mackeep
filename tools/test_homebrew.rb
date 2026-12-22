# Run the release updater against synthetic tap files without contacting Homebrew.
require "json"
require "tmpdir"
require "rbconfig"

workflow = File.read(File.expand_path("../.github/workflows/homebrew.yaml", __dir__))
updater = workflow.split("<<'RUBY'\n", 2).fetch(1).split(/^ +RUBY$/, 2).first
targets = %w[macos-arm64 linux-arm64 linux-x86_64]
Dir.mktmpdir do |dir|
  Dir.chdir(dir) do
    formula = targets.map do |target|
      %(  url "https://github.com/Joynik/Mackeep/releases/download/0.29.0/mackeep-cli-0.29.0-#{target}.tar.gz"\n  sha256 "#{'a' * 64}"\n)
    end.join
    File.write("formula.rb", %(  version "0.29.0"\n) + formula)
    File.write("cask.rb", %(  version "0.29.0"\n  sha256 "#{'a' * 64}"\n  app "Mackeep.app"\n))
    %w[0.30.0 0.31.0].each do |version|
      names = targets.map { |target| "mackeep-cli-#{version}-#{target}.tar.gz" }
      names << "Mackeep-#{version}-macos-arm64.dmg"
      assets = names.map { |name| {name: name, digest: "sha256:#{'b' * 64}", state: "uploaded"} }
      File.write("release.json", JSON.generate(tag_name: version, assets: assets))
      abort "Updater failed" unless system(RbConfig.ruby, "-rjson", "-e", updater, "release.json", "formula.rb", "cask.rb")
      links = File.readlines("cask.rb", chomp: true).grep(/^  binary /)
      abort "Incorrect CLI link" unless links == ['  binary "#{appdir}/Mackeep.app/Contents/Resources/mackeep-cli/mackeep-cli"']
    end
  end
end
