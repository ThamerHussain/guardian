cask "guardian" do
  version "1.1.2"
  sha256 "06a2e8acf391d4cf4286def26aae1f98c3670650279754fad92f3e3cefaea1f7"

  url "https://github.com/ThamerHussain/guardian/releases/download/v#{version}/Guardian.dmg"
  name "Guardian"
  desc "Lock the keyboard and trackpad with Touch ID unlock; the screen stays visible"
  homepage "https://github.com/ThamerHussain/guardian"

  depends_on macos: :sonoma
  depends_on arch: :arm64

  app "Guardian.app"

  zap trash: "~/Library/Preferences/local.guardian.app.plist"

  caveats <<~EOS
    Guardian is not notarized, so macOS blocks the first launch.
    Right-click Guardian in Applications and choose Open, or allow it in
    System Settings → Privacy & Security.

    Then click Grant next to Accessibility and switch Guardian on.
    Keep a way out the first time: holding the power button force-restarts the Mac.
  EOS
end
