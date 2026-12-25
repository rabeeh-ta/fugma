import Foundation
import FigCodec

/// figtool folder keytest : shortcuts on keyboards of other languages. Uses the keyboards macOS brings along, and changes no setting.
func keyTest() -> Bool {
  setvbuf(stdout, nil, _IOLBF, 0); var ok = 0, bad = 0; func check(_ w: String, _ b: Bool, _ more: @autoclosure () -> String = "") { if b { ok += 1 } else { bad += 1; print("FAIL", w, more()) } }
  typealias D = KeyLayout.Deed; func at(_ b: KeyBoard, _ sign: String, _ m: KeyPress.Mods = []) -> KeyPress { KeyPress(b.key(sign)?.code ?? 999, m) }
  let us = KeyBoard.named("US")!, plain = KeyTurner(.generic, us); check("a U.S. keyboard is left alone", plain.idle); for k in KeyBoard.writing { for m in [[], .command, .shift, .option, [.shift, .command]] as [KeyPress.Mods] { if plain.turn(KeyPress(k, m)) != nil { check("key \(k) changed", false) } } }; check("so are its words", plain.label("⌘\\") == "⌘\\" && plain.label("⌘,") == "⌘,")

  // Every layout, on its own keyboard: each deed can be reached, and no two share a press
  for l in KeyLayout.allCases { guard let b = l.board else { check("\(l.name) has a keyboard", false); continue }; let t = KeyTurner(l, b); var used: [KeyPress: D] = [:]
    for d in D.allCases { for (i, s) in l.signs(d).enumerated() { guard let k = b.key(s.sign) else { check("\(l.name): \(d) \(s.sign) is on the keyboard", false); continue }
      let p = KeyPress(k.code, s.mods), r = t.turn(p) ?? p, want = d == .zoomIn || d == .zoomOut ? KeyPress(d.usual.code, s.mods) : d.usual; check("\(l.name): \(s.mods.signs)\(s.sign) is \(d)", r == want, "\(r)"); if i == 0 { check("\(l.name): \(s.mods.signs)\(s.sign) only does one thing", used[p] == nil, "\(d) and \(used[p]!)"); used[p] = d } } }
    // Letters by letter, numbers by place
    for (n, c) in ["a", "q", "w", "z", "y", "m", "v"].enumerated() { let p = at(b, c, n % 2 == 0 ? [] : .command), r = t.turn(p) ?? p; check("\(l.name): \(c)", KeyTurner.writes(r) == c, "\(r)") }
    for (k, n) in [(18, "1"), (21, "4"), (29, "0")] as [(UInt16, String)] { let r = t.turn(KeyPress(k)) ?? KeyPress(k); check("\(l.name): \(n)", KeyTurner.writes(r) == n, "\(r)") } }

  // The ones people would notice
  let fr = KeyBoard.named("French")!, f = KeyTurner(.french, fr); check("French: ⌘# hides the panels", f.turn(at(fr, "#", .command)) == D.panels.usual && f.turn(at(fr, "#")) == D.panels.usual); check("French: £ with Shift too", f.turn(at(fr, "£", .shift)) == D.parent.usual); check("French: ⌥A is the letter, not the place", f.turn(KeyPress(12, .option)) == KeyPress(0, .option)); check("French: & sets 10 %", KeyTurner.writes(f.turn(KeyPress(18))!) == "1")
  check("French words", f.label("⌘\\") == "#" && f.label("⌘]") == "⌘$" && f.label("⇧'") == "⌘£" && f.label("⌥/") == "⌥:" && f.label("⌘/") == "⌘:", [f.label("⌘\\"), f.label("⌘]"), f.label("⇧'"), f.label("⌥/"), f.label("⌘/")].joined(separator: " ")); check("French: the comma alone does nothing", f.turn(at(fr, ",")).map { KeyTurner.writes($0) } == ",")
  let de = KeyBoard.named("German")!, g = KeyTurner(.german, de); check("German: ü does nothing", g.turn(at(de, "ü"))?.code == KeyTurner.nothing, "\(g.turn(at(de, "ü")) as Any)"); check("German: Ö sends to back", g.turn(at(de, "ö")) == D.back.usual); check("German: + zooms in", g.turn(at(de, "+", .command)) == KeyPress(24, .command)); check("German: Z and Y", KeyTurner.writes(g.turn(at(de, "z", .command))!) == "z" && g.turn(at(de, "z", .command))!.code == 6)
  check("German words", g.label("⇧⌘'") == "⇧#" && g.label("]") == "Ä" && g.label("⇧⌘<") == "⇧⌘ß" && g.label("⌘C") == "⌘C" && g.label("+") == "+" && g.label("−") == "−", [g.label("⇧⌘'"), g.label("]"), g.label("⇧⌘<")].joined(separator: " ")); check("German: ⌘, finds actions, so Settings has no key", g.label("⌘,") == "" && g.menu(",", .command).key == "" && g.turn(at(de, ",", .command)) == D.actions.usual)
  check("menus", g.menu("]", .command) == ("ä", .command) && g.menu("\\", .command) == (".", .command) && g.menu("c", .command) == ("c", .command) && g.menu("=", .command) == ("+", .command) && f.menu("\\", .command) == ("@", .command), "\(g.menu("]", .command)) \(g.menu("\\", .command)) \(g.menu("=", .command)) \(f.menu("\\", .command))"); let da = KeyTurner(.danish, KeyBoard.named("Danish")!); check("Danish: $ alone stands in no menu", da.menu("\\", .command).key == "" && da.label("⌘\\") == "$")

  // Keyboards without a table, and ones without a to z
  let dv = KeyBoard.named("Dvorak")!, v = KeyTurner(.generic, dv); check("Dvorak: signs and letters where they are printed", v.turn(at(dv, "[")) == D.back.usual && v.turn(at(dv, "/", .command)) == D.actions.usual && KeyTurner.writes(v.turn(at(dv, "v"))!) == "v"); let ru = KeyBoard.named("Russian")!, r = KeyTurner(.generic, ru); check("Cyrillic: by place", KeyTurner.writes(r.turn(KeyPress(9))!) == "v" && KeyTurner.writes(r.turn(KeyPress(33))!) == "[" && r.turn(KeyPress(33, .command)) == D.backward.usual)
  let mix = KeyTurner(.german, us); check("German shortcuts on a U.S. keyboard: signs it lacks stay in place", (mix.turn(KeyPress(33)) ?? KeyPress(33)) == D.back.usual && mix.turn(at(us, "#", .command)) == D.grid.usual, "\(mix.turn(at(us, "#", .command)) as Any)")
  let ids: [(String, KeyLayout)] = [("com.apple.keylayout.French", .french), ("com.apple.keylayout.ABC-QWERTZ", .german), ("com.apple.keylayout.US", .generic), ("com.apple.keylayout.ABC", .generic), ("com.apple.inputmethod.Kotoeri.RomajiTyping.Japanese", .japanese), ("com.apple.inputmethod.Korean.2SetKorean", .korean), ("com.apple.inputmethod.SCIM.ITABC", .pinyin), ("com.apple.keylayout.Spanish-ISO", .spanish), ("com.apple.keylayout.LatinAmerican", .latin), ("com.apple.keylayout.Canadian-CSA", .generic)]
  for (id, l) in ids { check(id, KeyLayout(system: id) == l) }; print("this Mac:", KeyLayout(system: KeyBoard.current().id).name); print("keytest \(ok) right, \(bad) wrong"); return bad == 0
}
