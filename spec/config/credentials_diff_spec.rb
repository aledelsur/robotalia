require "spec_helper"
require "open3"

# With a diff driver assigned, `git diff`, `git log -p` and `git show` print the
# credentials decrypted to whoever reads them, coding agents and their logs included.
# `bin/rails credentials:diff --enroll` assigns one, so don't run it here.
RSpec.describe "Encrypted credentials in git" do
  project = File.expand_path("../..", __dir__)

  %w[config/credentials.yml.enc config/credentials/production.yml.enc].each do |path|
    it "assigns no diff driver to #{path}" do
      output, status = Open3.capture2("git", "check-attr", "diff", "--", path, chdir: project)

      expect(status).to be_success
      expect(output.strip).to eq("#{path}: diff: unspecified")
    end
  end
end
