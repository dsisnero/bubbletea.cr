require "./spec_helper"

# Go's `tea.Key.String()` delegates straight to `uv.Key.String()`
# (`vendor/bubbletea/key.go:351`), whose implementation is
# `vendor/ultraviolet/key.go:391`:
#
#     if len(k.Text) > 0 && k.Text != " " {
#         return k.Text
#     }
#     return k.Keystroke()
#
# Two consequences worth pinning down: a lone space is a *named* key ("space"),
# not its text, and a modified key only reads as its modifier when it carries no
# text.
describe "Tea::Key#string" do
  it "returns the text of a printable key" do
    Tea::Key.new("n", 0, 'n'.ord).string.should eq "n"
  end

  it "returns the keystroke for a space key, whose text Go treats as unnamed" do
    key = Tea::Key.new(" ", 0, Tea::KeySpace)
    key.string.should eq "space"
    key.keystroke.should eq "space"
    key.to_s.should eq "space"
  end

  it "returns the keystroke for a bare space code with no text" do
    Tea::Key.new("", 0, Tea::KeySpace).string.should eq "space"
  end

  it "returns the keystroke for named and modified keys" do
    Tea::Key.new("", 0, Tea::KeyTab).string.should eq "tab"
    Tea::Key.new("", Tea::ModCtrl, 'c'.ord).string.should eq "ctrl+c"
    Tea::Key.new("", Tea::ModShift, Tea::KeyTab).string.should eq "shift+tab"
    Tea::Key.new("", Tea::ModCtrl, 'n'.ord).string.should eq "ctrl+n"
  end

  it "returns the text of a modified key that carries one, as Go does" do
    # Real terminal input leaves Text empty for control keys, so a KeyPressMsg
    # built with Text set will not match a "ctrl+n" binding — `key.Matches` sees
    # the text. The keystroke still says "ctrl+n".
    Tea::Key.new("n", Tea::ModCtrl, 'n'.ord).string.should eq "n"
    Tea::Key.new("n", Tea::ModCtrl, 'n'.ord).keystroke.should eq "ctrl+n"
  end
end
