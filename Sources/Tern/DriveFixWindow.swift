import AppKit
import FigCodec

/// Test commands for what lies around the canvas:
///   answer with a button     reply Save | Cancel        what the next questions get
///   said                     the last question and how many there were
///   winsize                  size of the window and of the strip of tabs
///   movetab from to          as a drag does
///   setting n choice         the nth row of choices in the open settings; prefs says what is stored
///   seektext words           types into the open search panel
///   offmenus                 menu items that are off
extension Driver {
  func windowLine(_ w: [String], _ line: String) -> Double? {
    let b = editor.browser
    switch w[0] {
    case "reply": Sheet.answers = line.dropFirst(6).components(separatedBy: " | ")
    case "said": log += "   said (\(Driver.asked) so far): \(Sheet.asked.replacingOccurrences(of: "\n", with: " "))\n"
    case "winsize": log += "   window \(Int(editor.window.frame.width))x\(Int(editor.window.frame.height)), \(b.sessions.count) tabs in \(Int(b.shell.tabs.frame.width))\n"
    case "movetab": b.moveTab(Int(w[1])!, Int(w[2])!); log += "   order: " + b.shell.tabs.tabs.enumerated().map { ($0 == b.shell.tabs.index ? "*" : "") + $1.title }.joined(separator: " ") + "\n"
    case "setting":
      func all(_ v: NSView) -> [Segmented] { v.subviews.flatMap { ($0 as? Segmented).map { [$0] } ?? all($0) } }
      let l = Popup.current?.contentView.map(all) ?? []; guard let n = Int(w[1]), l.indices.contains(n), let i = Int(w[2]) else { log += "FAILED: no such setting\n"; return 0.1 }; l[n].index = i; l[n].pick(i)
    case "bigstep": Prefs.step = Double(w[1])!
    case "prefs": log += "   look \(Theme.current.rawValue), reopens \(Prefs.reopens), step \(Prefs.step), agents \(Access.current), tabs \(Prefs.tabs.files.count) at \(Prefs.tabs.at)\n"
    case "seektext": if let p = Popup.current?.contentView?.subviews.first as? SearchPanel { p.input.stringValue = String(line.dropFirst(9)); p.controlTextDidChange(Notification(name: NSControl.textDidChangeNotification)) } else { log += "FAILED: no search panel\n" }
    case "offmenus": log += "   off: " + editor.allCommands(focus: editor.canvas).filter { !$0.on }.map(\.title).joined(separator: ", ") + "\n"
    default: return nil }
    return 0.3
  }
}
