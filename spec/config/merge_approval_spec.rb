require "spec_helper"
require "json"

# The owner reviews every pull request before it is merged (CLAUDE.md, Workflow). This
# rule makes Claude Code ask before it runs the merge command.
RSpec.describe "Merge approval" do
  it "has Claude Code ask before gh pr merge" do
    settings = JSON.parse(File.read(File.expand_path("../../.claude/settings.json", __dir__)))

    expect(settings.dig("permissions", "ask")).to include("Bash(gh pr merge:*)")
  end
end
