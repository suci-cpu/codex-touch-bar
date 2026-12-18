cask "codex-touch-bar" do
  arch arm: "arm64", intel: "x86_64"

  version "0.4.8"
  sha256 arm:   "29dae093c34b81135b697868865e776d8be5e28ac9297a21e2824e43eade218d",
         intel: "d245e389bfe64f8b3412b9e97cb4cf6c62f84606790a7396d16bf21e4897849c"

  url "https://github.com/suci-cpu/codex-touch-bar/releases/download/v#{version}/Codex-Touch-Bar-#{version}-macos-#{arch}.zip"
  name "Codex Touch Bar"
  desc "Display local Codex activity on the Touch Bar or Dock"
  homepage "https://github.com/suci-cpu/codex-touch-bar"

  depends_on macos: :sequoia

  app "Codex Touch Bar.app"
end
