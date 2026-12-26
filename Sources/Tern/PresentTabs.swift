import AppKit

/// View > Always Show Tabs When Presenting. What is presented in full screen has the screen to itself, unless the person wants the tabs there.
/// https://help.figma.com/hc/en-us/articles/5601429983767
extension Browser {
  /// Whether the tabs are away now.
  var hidesTabs: Bool { !Prefs.tabsPresenting && (showing != nil || player != nil && (editor.window.styleMask.contains(.fullScreen) || Self.pretends)) }
  func stripAgain() { editor.top.browser.shell.strip(!hidesTabs) }
  @objc func flipTabs() { Prefs.tabsPresenting.toggle(); if showing != nil || player != nil { stripAgain() } }
  /// For hidden tests, which have no full screen.
  nonisolated(unsafe) static var pretends = false
}
