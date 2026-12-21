cask "guardian" do
  version "1.1.3"
  sha256 "6b9c761764c50986d6035743769c233978a0ae671b0a78a97e129c6ae6fce97c"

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
