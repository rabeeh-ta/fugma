import Foundation
import CoreGraphics
import ImageIO
import FigCodec
// figtool <file.fig>                         list pages
// figtool <file.fig> <page> <out.png> [frame] render a page, or its nth top-level layer
func ms(_ t: Date) -> String { String(format: "%.0f ms", Date().timeIntervalSince(t) * 1000) }
let a = CommandLine.arguments
var t = Date(); Trace.mark("start")
if let v = ProcessInfo.processInfo.environment["SMALLEST"] { Painter.smallest = CGFloat(Double(v)!) }
Painter.exactPlains = ProcessInfo.processInfo.environment["EXACT_PLAINS"] != nil
if let k = ProcessInfo.processInfo.environment["TERN_KEPT"] { Kept.folder = URL(fileURLWithPath: k) }
if a.count > 3, a[2] == "kepttest" { try keptTest(URL(fileURLWithPath: a[1]), URL(fileURLWithPath: a[3])); exit(0) }
if a.count > 3, a[2] == "shadowcheck" { try shadowCheck(URL(fileURLWithPath: a[1]), Int(a[3])!, a.count > 4 ? Int(a[4])! : 40); exit(0) }
if a.count > 5, a[2] == "viewtest" { try viewTest(URL(fileURLWithPath: a[1]), Int(a[3])!, a[4], CGFloat(Double(a[5])!)); exit(0) }
if a.count > 4, a[2] == "tilecost" { try tileCost(URL(fileURLWithPath: a[1]), Int(a[3])!, Int(a[4])!, a.count > 5 ? Double(a[5])! : 40); exit(0) }
if a.count > 4, a[2] == "parallel" { try parallelCheck(URL(fileURLWithPath: a[1]), Int(a[3])!, Int(a[4])!, a.count > 5 ? Int(a[5])! : 12); exit(0) }
if a.count > 2, a[2] == "guard" { try guardSpeed(URL(fileURLWithPath: a[1]), a.count > 3 ? a[3] : nil, a.count > 4 ? a[4] : nil); exit(0) }     // see guard.swift
if a.count > 2, a[2] == "handsteps" { try handSteps(URL(fileURLWithPath: a[1]), page: a.count > 3 ? Int(a[3])! : 0); exit(0) }     // see handsteps.swift
if a.count > 2, a[2] == "touchtest" { try touchTest(URL(fileURLWithPath: a[1])); exit(0) }     // see touchtest.swift
if a.count > 2, a[2] == "keepertest" { try keeperTest(URL(fileURLWithPath: a[1]), page: a.count > 3 ? Int(a[3]) : nil); exit(0) }     // see keepertest.swift
if a.count > 2, a[2] == "sumtest" { try sumTest(URL(fileURLWithPath: a[1]), a.count > 3 ? URL(fileURLWithPath: a[3]) : nil); exit(0) }     // see sumtest.swift
if a.count > 2, a[2] == "holdtest" { try holdTest(URL(fileURLWithPath: a[1]), wait: a.count > 3 && a[3] == "wait"); exit(0) }     // see holdtest.swift
if a.count > 3, a[2] == "soak" { try soak(URL(fileURLWithPath: a[1]), Double(a[3])!, stay: a.count > 4 ? Int(a[4])! : 1, pages: a.count > 5 && a[5] != "heavy" ? a[5].split(separator: ",").compactMap { Int($0) } : nil); exit(0) }     // see soak.swift
if a.count > 3, a[2] == "stress" { try stress(URL(fileURLWithPath: a[1]), Double(a[3])!); exit(0) }
if a.count > 3, a[2] == "playtest" { try playTest(URL(fileURLWithPath: a[1]), Double(a[3])!, a.count > 4 ? a[4] : nil); exit(0) }
if a.count > 5, a[2] == "under" { try under(URL(fileURLWithPath: a[1]), Int(a[3])!, Double(a[4])!, Double(a[5])!); exit(0) }
if a.count > 3, a[2] == "texts" { try texts(URL(fileURLWithPath: a[1]), a[3...].map { Int($0)! }); exit(0) }
if a.count > 2, a[2] == "exits" { try exits(URL(fileURLWithPath: a[1]), a.count > 3 ? Int(a[3])! : 10); exit(0) }
if a.count > 2, a[2] == "filterchart" { try filterChart(URL(fileURLWithPath: a[1])); exit(0) }
if a.count > 2, a[2] == "finechart" { try fineChart(URL(fileURLWithPath: a[1])); exit(0) }
if a.count > 2, a[2] == "filtertest" { exit(try filterTest(URL(fileURLWithPath: a[1])) ? 0 : 1) }
if a.count > 2, a[2] == "newsample" { try newSample(URL(fileURLWithPath: a[1])); exit(0) }
if a.count > 3, a[2] == "comparetest" { try compareTest(URL(fileURLWithPath: a[1]), URL(fileURLWithPath: a[3]), keep: a.last == "keep"); exit(0) }
if a.count > 3, a[2] == "compare" { try compareFiles(URL(fileURLWithPath: a[1]), URL(fileURLWithPath: a[3])); exit(0) }
if a.count > 2, a[2] == "linktest" { try linkTest(URL(fileURLWithPath: a[1]), a.count > 3 ? URL(fileURLWithPath: a[3]) : nil, a.count > 4 ? Double(a[4])! : 15); exit(0) }
if a.count > 2, a[2] == "shapetest" { try shapeTest(URL(fileURLWithPath: a[1])); exit(0) }     // figtool folder shapetest
if a.count > 2, a[2] == "variablestest" { exit(try VariablesCheck.run(URL(fileURLWithPath: a[1]), keep: a.contains("keep")) ? 0 : 1) }
if a.count > 2, a[2] == "modescheck" { exit(try ModesCheck.run(URL(fileURLWithPath: a[1])) ? 0 : 1) }
if a.count > 2, a[2] == "variablesmore" { exit(try VariablesMore.run(URL(fileURLWithPath: a[1])) ? 0 : 1) }
if a.count > 2, a[2] == "variablesreal" { exit(try VariablesMore.real(URL(fileURLWithPath: a[1])) ? 0 : 1) }
if a.count > 2, a[2] == "sizestest" { try sizesTest(URL(fileURLWithPath: a[1])); exit(0) }
if a.count > 2, a[2] == "extrastest" { try extrasTest(a.count > 3 ? URL(fileURLWithPath: a[1]) : nil, URL(fileURLWithPath: a.count > 3 ? a[3] : a[1])); exit(0) }
if a.count > 2, a[2] == "closetest" { try closeTest(URL(fileURLWithPath: a[1])); exit(0) }
if a.count > 3, a[2] == "mcptest" { try mcpTest(URL(fileURLWithPath: a[1]), URL(fileURLWithPath: a[3]), app: a.count > 4 ? URL(fileURLWithPath: a[4]) : nil); exit(0) }
if a.count > 2, a[2] == "notes" { showExtras(try Engine(URL(fileURLWithPath: a[1]))); exit(0) }
if a.count > 2, a[2] == "effectsheet" { try effectSheet(URL(fileURLWithPath: a[1]), a.count > 3 ? URL(fileURLWithPath: a[3]) : nil); exit(0) }
if a.count > 2, a[2] == "effectstest" { try effectsTest(URL(fileURLWithPath: a[1]), a.count > 3 ? URL(fileURLWithPath: a[3]) : nil); exit(0) }
if a.count > 2, a[2] == "helperstest" { try helpersTest(URL(fileURLWithPath: a[1]), a.count > 3 ? URL(fileURLWithPath: a[3]) : nil); exit(0) }
if a.count > 2, a[2] == "newtest" { try newTest(URL(fileURLWithPath: a[1])); exit(0) }
if a.count > 2, a[2] == "gapstest" { try gapsTest(URL(fileURLWithPath: a[1]), keep: a.count > 3 ? URL(fileURLWithPath: a[3]) : nil); exit(0) }
if a.count > 2, a[2] == "canvastest" { try canvasTest(URL(fileURLWithPath: a[1]), big: a.count > 3 ? URL(fileURLWithPath: a[3]) : nil); exit(0) }
if a.count > 2, a[2] == "siftspeed" { try siftSpeed(URL(fileURLWithPath: a[1])); exit(0) }
if a.count > 2, a[2] == "modeusetest" { try modeUseTest(URL(fileURLWithPath: a[1])); exit(0) }
if a.count > 2, a[2] == "modeusereal" { try modeUseReal(URL(fileURLWithPath: a[1])); exit(0) }
if a.count > 2, a[1] == "menustest" { try menusTest(URL(fileURLWithPath: a[2])); exit(0) }
if a.count > 2, a[2] == "offertest" { try offerTest(URL(fileURLWithPath: a[1])); exit(0) }
if a.count > 2, a[2] == "offerreal" { try offerReal(URL(fileURLWithPath: a[1])); exit(0) }
if a.count > 2, a[2] == "agenttest" { try agentTest(URL(fileURLWithPath: a[1])); exit(0) }
if a.count > 2, a[2] == "makingtest" { try makingTest(URL(fileURLWithPath: a[1]), a.count > 3 ? URL(fileURLWithPath: a[3]) : nil); exit(0) }
if a.count > 2, a[2] == "overridetest" { exit(try overrideTest(URL(fileURLWithPath: a[1])) ? 0 : 1) }
if a.count > 3, a[2] == "slotbig" { try slotBig(URL(fileURLWithPath: a[1]), URL(fileURLWithPath: a[3])); exit(0) }
if a.count > 2, a[2] == "landtest" { exit(try landTest(URL(fileURLWithPath: a[1])) ? 0 : 1) }
if a.count > 2, a[2] == "movetest" { exit(try moveTest(URL(fileURLWithPath: a[1])) ? 0 : 1) }
if a.count > 2, a[2] == "exportstest" { exit(try exportsTest(URL(fileURLWithPath: a[1])) ? 0 : 1) }
if a.count > 2, a[2] == "typingtest" { exit(try typingTest(URL(fileURLWithPath: a[1])) ? 0 : 1) }
if a.count > 2, a[2] == "detailtest" { exit(try detailTest(URL(fileURLWithPath: a[1])) ? 0 : 1) }
if a.count > 2, a[2] == "limittest" { exit(try limitTest(URL(fileURLWithPath: a[1])) ? 0 : 1) }
if a.count > 2, a[2] == "sendtest" { exit(try sendTest(URL(fileURLWithPath: a[1])) ? 0 : 1) }
if a.count > 2, a[2] == "pulltest" { exit(try pullTest(URL(fileURLWithPath: a[1])) ? 0 : 1) }
if a.count > 2, a[2] == "scripttest" { exit(try scriptTest(URL(fileURLWithPath: a[1])) ? 0 : 1) }
if a.count > 2, a[2] == "hangtest" { exit(try hangTest(URL(fileURLWithPath: a[1])) ? 0 : 1) }
if a.count > 2, a[2] == "emojitest" { exit(emojiTest() ? 0 : 1) }
if a.count > 2, a[2] == "ownsnaptest" { exit(try ownSnapTest(URL(fileURLWithPath: a[1])) ? 0 : 1) }
if a.count > 2, a[2] == "slicetest" { exit(try sliceTest(URL(fileURLWithPath: a[1])) ? 0 : 1) }
if a.count > 2, a[2] == "pixeltest" { exit(try pixelTest(URL(fileURLWithPath: a[1])) ? 0 : 1) }
if a.count > 2, a[2] == "besidetest" { exit(try besideTest(URL(fileURLWithPath: a[1])) ? 0 : 1) }
if a.count > 2, a[2] == "manytexttest" { exit(try manyTextTest(URL(fileURLWithPath: a[1])) ? 0 : 1) }
if a.count > 2, a[2] == "eachtest" { exit(try eachTest(URL(fileURLWithPath: a[1])) ? 0 : 1) }
if a.count > 2, a[2] == "wordcliptest" { exit(try wordClipTest(URL(fileURLWithPath: a[1])) ? 0 : 1) }
if a.count > 2, a[2] == "fillstest" { exit(try fillsTest(URL(fileURLWithPath: a[1])) ? 0 : 1) }
if a.count > 2, a[2] == "applycopiestest" { exit(try applyCopiesTest(URL(fileURLWithPath: a[1])) ? 0 : 1) }
if a.count > 2, a[2] == "typesettingstest" { exit(try typeSettingsTest(URL(fileURLWithPath: a[1])) ? 0 : 1) }
if a.count > 2, a[2] == "fonttest" { exit(try fontTest(URL(fileURLWithPath: a[1])) ? 0 : 1) }
if a.count > 2, a[2] == "boldtest" { exit(try boldTest(URL(fileURLWithPath: a[1])) ? 0 : 1) }
if a.count > 2, a[2] == "pagetest" { exit(try pageTest(URL(fileURLWithPath: a[1])) ? 0 : 1) }
if a.count > 2, a[2] == "lettertest" { exit(try letterTest(URL(fileURLWithPath: a[1])) ? 0 : 1) }
if a.count > 2, a[2] == "findtest" { exit(try findTest(URL(fileURLWithPath: a[1])) ? 0 : 1) }
if a.count > 2, a[2] == "smarttest" { exit(try smartTest(URL(fileURLWithPath: a[1])) ? 0 : 1) }
if a.count > 2, a[2] == "stretchtest" { exit(try stretchTest(URL(fileURLWithPath: a[1])) ? 0 : 1) }
if a.count > 2, a[2] == "keytest" { exit(keyTest() ? 0 : 1) }
if a.count > 2, a[2] == "tabtest" { exit(tabtest() ? 0 : 1) }
if a.count > 2, a[2] == "undertest" { exit(try underTest(URL(fileURLWithPath: a[1])) ? 0 : 1) }
if a.count > 2, a[2] == "growtest" { exit(try growTest(URL(fileURLWithPath: a[1])) ? 0 : 1) }
if a.count > 2, a[2] == "pagecopytest" { exit(try pageCopyTest(URL(fileURLWithPath: a[1])) ? 0 : 1) }
if a.count > 2, a[2] == "focustimes" { try focusTimes(URL(fileURLWithPath: a[1])); exit(0) }     // see focustest.swift
if a.count > 2, a[2] == "devtest" { exit(try devTest(URL(fileURLWithPath: a[1])) ? 0 : 1) }
if a.count > 2, a[2] == "devviewtest" { exit(try devViewTest(URL(fileURLWithPath: a[1])) ? 0 : 1) }
if a.count > 2, a[2] == "brushtest" { exit(try brushTest(URL(fileURLWithPath: a[1])) ? 0 : 1) }
if a.count > 2, a[2] == "effectorder" { exit(try effectOrderTest(URL(fileURLWithPath: a[1])) ? 0 : 1) }
if a.count > 2, a[2] == "pasteplacetest" { exit(pastePlaceTest() ? 0 : 1) }
if a.count > 2, a[2] == "profiletest" { exit(try profileTest(URL(fileURLWithPath: a[1])) ? 0 : 1) }
if a.count > 2, a[2] == "profilerun" { exit(try profileRun(URL(fileURLWithPath: a[1])) ? 0 : 1) }
if a.count > 2, a[2] == "giftest" { exit(try gifTest(URL(fileURLWithPath: a[1])) ? 0 : 1) }
if a.count > 2, a[2] == "widetest" { exit(try wideTest(URL(fileURLWithPath: a[1])) ? 0 : 1) }
if a.count > 2, a[2] == "droppertest" { exit(try dropperTest(URL(fileURLWithPath: a[1])) ? 0 : 1) }
if a.count > 2, a[2] == "croptest" { exit(try cropTest(URL(fileURLWithPath: a[1])) ? 0 : 1) }
if a.count > 2, a[2] == "endstest" { exit(try endsTest(URL(fileURLWithPath: a[1])) ? 0 : 1) }
if a.count > 2, a[2] == "effectmore" { exit(try effectMore(URL(fileURLWithPath: a[1])) ? 0 : 1) }
if a.count > 2, a[2] == "inserttest" { exit(try insertTest(URL(fileURLWithPath: a[1])) ? 0 : 1) }
if a.count > 2, a[2] == "settest" { exit(try setTest(URL(fileURLWithPath: a[1])) ? 0 : 1) }
if a.count > 2, a[2] == "multitest" { exit(try multiTest(URL(fileURLWithPath: a[1])) ? 0 : 1) }
if a.count > 2, a[2] == "playagain" { try playAgain(URL(fileURLWithPath: a[1]), a.count > 3 && a[3] == "tell"); exit(0) }
if a.count > 2, a[2] == "actiontest" { exit(try actionTest(URL(fileURLWithPath: a[1]), a.count > 3 ? URL(fileURLWithPath: a[3]) : nil) ? 0 : 1) }
if a.count > 3, a[2] == "heavyplay" { try heavyPlay(URL(fileURLWithPath: a[1]), URL(fileURLWithPath: a[3])); exit(0) }
if a.count > 2, a[2] == "linkownertest" { exit(try linkOwners(URL(fileURLWithPath: a[1])) ? 0 : 1) }
if a.count > 2, a[2] == "linkedittest" { exit(try linkEdits(URL(fileURLWithPath: a[1])) ? 0 : 1) }
if a.count > 2, a[2] == "playvaluetest" { exit(try playValueTest(URL(fileURLWithPath: a[1]), a.count > 3 ? URL(fileURLWithPath: a[3]) : nil) ? 0 : 1) }
if a.count > 2, a[2] == "followtest" { exit(try followTest(URL(fileURLWithPath: a[1])) ? 0 : 1) }
if a.count > 2, a[2] == "followsurvey" { try followSurvey(URL(fileURLWithPath: a[1])); exit(0) }
if a.count > 2, a[2] == "scaledtest" { exit(try scaledTest(URL(fileURLWithPath: a[1])) ? 0 : 1) }
if a.count > 2, a[2] == "insidelines" { exit(try insideLines(URL(fileURLWithPath: a[1])) ? 0 : 1) }
if a.count > 4, a[2] == "dragtime" { try dragTime(URL(fileURLWithPath: a[1]), page: Int(a[3])!, Int(a[4])!, steps: a.count > 5 ? Int(a[5]) ?? 40 : 40); exit(0) }
if a.count > 2, a[2] == "svgoutsurvey" { exit(try svgOutSurvey(URL(fileURLWithPath: a[1]), most: a.count > 3 ? Int(a[3]) ?? 12 : 12) ? 0 : 1) }
if a.count > 2, a[2] == "svgouttest" { exit(try svgOutTest(URL(fileURLWithPath: a[1]), keep: a.count > 3 ? URL(fileURLWithPath: a[3]) : nil) ? 0 : 1) }
if a.count > 4, a[2] == "shows" { try showsLayer(URL(fileURLWithPath: a[1]), page: Int(a[3])!, Int(a[4])!); exit(0) }
if a.count > 3, a[2] == "dragmany" { try dragMany(URL(fileURLWithPath: a[1]), Int(a[3])!, steps: a.count > 4 ? Int(a[4]) ?? 60 : 60); exit(0) }
if a.count > 2, a[2] == "rest" { exit(try restSweep(URL(fileURLWithPath: a[1]), seed: a.count > 3 ? UInt64(a[3]) ?? 1 : 1) ? 0 : 1) }
if a.count > 2, a[2] == "combinedsurvey" { try combinedSurvey(URL(fileURLWithPath: a[1])); exit(0) }
if a.count > 2, a[2] == "carry" { exit(try carry(URL(fileURLWithPath: a[1]), count: a.count > 3 ? Int(a[3])! : 20, seed: a.count > 4 ? UInt64(a[4])! : 1) ? 0 : 1) }
if a.count > 2, a[2] == "chain" { exit(try chain(URL(fileURLWithPath: a[1]), steps: a.count > 3 ? Int(a[3])! : 60, seed: a.count > 4 ? UInt64(a[4])! : 1) ? 0 : 1) }
if a.count > 2, a[2] == "sweep" { exit(try sweep(URL(fileURLWithPath: a[1]), each: a.count > 3 ? Int(a[3])! : 1, seed: a.count > 4 ? UInt64(a[4])! : 1, only: a.count > 5 ? a[5] : nil) ? 0 : 1) }     // see sweep.swift
if a.count > 2, a[2] == "copyouttest" { exit(try copyOutTest(URL(fileURLWithPath: a[1])) ? 0 : 1) }
if a.count > 2, a[2] == "placestest" { exit(try placesTest(URL(fileURLWithPath: a[1])) ? 0 : 1) }
if a.count > 2, a[2] == "rowtest" { exit(try rowTest(URL(fileURLWithPath: a[1])) ? 0 : 1) }
if a.count > 2, a[2] == "sketchtest" { exit(try sketchTest(URL(fileURLWithPath: a[1])) ? 0 : 1) }
if a.count > 3, a[2] == "sketchshots" { try sketchShots(URL(fileURLWithPath: a[1]), URL(fileURLWithPath: a[3]), a.count > 4 ? CGFloat(Double(a[4]) ?? 1) : 1); exit(0) }     // see sketchtest.swift
if a.count > 2, a[2] == "svgtest" { exit(try svgTest(URL(fileURLWithPath: a[1])) ? 0 : 1) }
if a.count > 2, a[2] == "svgshots" { try svgShots(URL(fileURLWithPath: a[1])); exit(0) }     // see svgtest.swift
if a.count > 2, a[2] == "filltest" { exit(try fillTest(URL(fileURLWithPath: a[1])) ? 0 : 1) }
if a.count > 2, a[2] == "gridtest" { exit(try gridTest(URL(fileURLWithPath: a[1])) ? 0 : 1) }
if a.count > 2, a[2] == "slotaimtest" { exit(try slotAimTest(URL(fileURLWithPath: a[1])) ? 0 : 1) }
if a.count > 2, a[2] == "kindtest" { exit(try kindTest(URL(fileURLWithPath: a[1])) ? 0 : 1) }
if a.count > 2, a[2] == "designcheck" { exit(try designCheckTest(URL(fileURLWithPath: a[1])) ? 0 : 1) }
if a.count > 2, a[2] == "twintest" { exit(try twinTest(URL(fileURLWithPath: a[1])) ? 0 : 1) }
if a.count > 2, a[2] == "suggesttest" { exit(try suggestTest(URL(fileURLWithPath: a[1])) ? 0 : 1) }
if a.count > 2, a[2] == "flextest" { exit(try flexTest(URL(fileURLWithPath: a[1])) ? 0 : 1) }
if a.count > 2, a[2] == "thintest" { exit(try thinTest(URL(fileURLWithPath: a[1])) ? 0 : 1) }
if a.count > 2, a[2] == "insizetest" { exit(try insizeTest(URL(fileURLWithPath: a[1])) ? 0 : 1) }
if a.count > 2, a[2] == "wraptest" { exit(try wrapTest(URL(fileURLWithPath: a[1])) ? 0 : 1) }
if a.count > 2, a[2] == "guidetest" { exit(try guideTest(URL(fileURLWithPath: a[1])) ? 0 : 1) }
if a.count > 2, a[2] == "vectortest" { exit(try vectorTest(URL(fileURLWithPath: a[1])) ? 0 : 1) }
if a.count > 2, a[2] == "tokentest" { exit(try tokenTest(URL(fileURLWithPath: a[1])) ? 0 : 1) }
if a.count > 2, a[2] == "figmaclip" { exit(try FigmaClipChecks.run(URL(fileURLWithPath: a[1]), samples: a.count > 3 ? URL(fileURLWithPath: a[3]) : nil) ? 0 : 1) }
if a.count > 2, a[2] == "clipcompare" { try FigmaClipChecks.compare(URL(fileURLWithPath: a[1]), only: a.count > 3 ? Int(a[3]) : nil); exit(0) }
if a.count > 2, a[2] == "stylecopy" { exit(try StyleCopyChecks.run(URL(fileURLWithPath: a[1])) ? 0 : 1) }
if a.count > 2, a[2] == "guidelinks" { exit(try GuideLinkChecks.run(URL(fileURLWithPath: a[1])) ? 0 : 1) }
if a.count > 2, a[2] == "motionvars" { exit(try MotionValueChecks.run(URL(fileURLWithPath: a[1])) ? 0 : 1) }
if a.count > 2, a[2] == "slotrules" { exit(try SlotRuleChecks.run(URL(fileURLWithPath: a[1])) ? 0 : 1) }
if a.count > 2, a[2] == "parts" { exit(try PartTrialChecks.survey(URL(fileURLWithPath: a[1])) ? 0 : 1) }
if a.count > 2, a[2] == "parttrial" { exit(try PartTrialChecks.run(URL(fileURLWithPath: a[1])) ? 0 : 1) }
if a.count > 2, a[2] == "stylemore" { exit(try StyleChecks.run(URL(fileURLWithPath: a[1])) ? 0 : 1) }
if a.count > 2, a[2] == "suppliedsurvey" { let g = try Engine(URL(fileURLWithPath: a[1])); try SuppliedSurvey.run(g.scene).forEach { print($0) }; withExtendedLifetime(g) {}; exit(0) }
if a.count > 2, a[2] == "copysurvey" { let g = try Engine(URL(fileURLWithPath: a[1])); try CopySurvey.run(g.scene).forEach { print($0) }; withExtendedLifetime(g) {}; exit(0) }   // figtool file copysurvey : lengths in copies that differ from what the file has worked out
if a.count > 2, a[2] == "flowsurvey" { let g = try Engine(URL(fileURLWithPath: a[1])); try FlowSurvey.run(g.scene, deep: a.count > 3).forEach { print($0) }; withExtendedLifetime(g) {}; exit(0) }   // figtool file flowsurvey [deep] : auto layout and texts that come out differently than they stand in the file
if a.count > 2, a[2] == "linksurvey" { let g = try Engine(URL(fileURLWithPath: a[1])); let s = g.scene
  // How long it takes to remove all interactions of a page, and whether undo brings back the same bytes. Nothing is saved.
  for (k, p) in s.pages.enumerated() { let t = Date(); if let r = try? s.removeLinks(page: p) { let ms = Date().timeIntervalSince(t) * 1000; _ = s.revert(r.step, g.archive); print("page \(k): \(s.everything(in: p).count) layers, \(r.count) removed, some stay \(r.stays), \(Int(ms)) ms, undone \(s.doc.edits.isEmpty)") } }
  // Whether anything is written about flows, and with which signs. Never the words.
  for (k, _) in s.pages.enumerated() { for f in s.flows(k) where !f.about.isEmpty { print("flow text: \(f.about.count) characters, signs \(Set(f.about.filter { !$0.isLetter && !$0.isNumber && $0 != " " }).map { "\($0.unicodeScalars.first!.value)" }.sorted())") } }
  if a.count < 4 { print(s.linkSurvey().joined(separator: "\n")) }; exit(0) }
if a.count > 2, a[2] == "playkeeptest" { exit(try playKeepTest(URL(fileURLWithPath: a[1]), a.count > 3 ? URL(fileURLWithPath: a[3]) : nil) ? 0 : 1) }
if a.count > 2, a[2] == "connecttest" { exit(try connectTest(URL(fileURLWithPath: a[1]), a.count > 3 ? URL(fileURLWithPath: a[3]) : nil) ? 0 : 1) }
if a.count > 2, a[2] == "prototest" { exit(try protoTest(URL(fileURLWithPath: a[1]), a.count > 3 ? URL(fileURLWithPath: a[3]) : nil) ? 0 : 1) }
if a.count > 2, a[2] == "pointworktest" { exit(try pointWorkTest(URL(fileURLWithPath: a[1])) ? 0 : 1) }
if a.count > 2, a[2] == "brushdrawtest" { exit(try brushDrawTest(URL(fileURLWithPath: a[1])) ? 0 : 1) }
if a.count > 2, a[2] == "penlooktest" { exit(try penLookTest(URL(fileURLWithPath: a[1])) ? 0 : 1) }
if a.count > 2, a[2] == "outlinetest" { exit(try outlineTest(URL(fileURLWithPath: a[1])) ? 0 : 1) }
if a.count > 2, a[2] == "manyvectorstest" { exit(try manyVectorsTest(URL(fileURLWithPath: a[1])) ? 0 : 1) }
if a.count > 2, a[2] == "regionpainttest" { exit(try regionPaintTest(URL(fileURLWithPath: a[1])) ? 0 : 1) }
if a.count > 2, a[2] == "textpathtest" { exit(try textPathTest(URL(fileURLWithPath: a[1])) ? 0 : 1) }
// figtool file realcheck [layers of one kind] [changes, as a pattern] [largest page] : every change of paints, lines, effects and shapes on layers of a real design.
if a.count > 2, a[2] == "realcheck" { exit(try RealCheck.run(URL(fileURLWithPath: a[1]), each: a.count > 3 ? Int(a[3]) ?? 1 : 1, only: a.count > 4 && a[4] != "-" ? a[4] : nil, most: a.count > 5 ? Int(a[5]) ?? 8000 : 8000) ? 0 : 1) }
if a.count > 2, a[2] == "leftspeed" { setvbuf(stdout, nil, _IOLBF, 0); try LeftSpeed.run(URL(fileURLWithPath: a[1]), most: a.count > 3 ? Int(a[3]) ?? 60_000 : 60_000); exit(0) }     // figtool file leftspeed [largest page]
if a.count > 2, a[2] == "realexport" { try realExport(URL(fileURLWithPath: a[1]), a.count > 3 ? Int(a[3]) ?? 1 : 1, a.count > 4 ? Int(a[4]) ?? 8000 : 8000); exit(0) }
if a.count > 2, a[2] == "turnedtest" { exit(try turnedTest(URL(fileURLWithPath: a[1])) ? 0 : 1) }
if a.count > 2, a[2] == "spacetest" { exit(try inSpaceTest(URL(fileURLWithPath: a[1])) ? 0 : 1) }
if a.count > 2, a[2] == "regionstest" { exit(try regionsTest(URL(fileURLWithPath: a[1])) ? 0 : 1) }
if a.count > 2, a[2] == "erasetest" { exit(try eraseTest(URL(fileURLWithPath: a[1])) ? 0 : 1) }
if a.count > 2, a[2] == "widthtest" { exit(try widthTest(URL(fileURLWithPath: a[1])) ? 0 : 1) }
if a.count > 2, a[2] == "glyphshapestest" { exit(try glyphShapesTest(URL(fileURLWithPath: a[1])) ? 0 : 1) }
if a.count > 2, a[2] == "buildtest" { exit(try buildTest(URL(fileURLWithPath: a[1])) ? 0 : 1) }
if a.count > 2, a[2] == "parttest" { exit(try partTest(URL(fileURLWithPath: a[1])) ? 0 : 1) }
if a.count > 2, a[2] == "partsfollow" { exit(try partsFollow(URL(fileURLWithPath: a[1]), Array(a.dropFirst(3))) ? 0 : 1) }
if a.count > 2, a[2] == "partsprops" { exit(try partsProps(URL(fileURLWithPath: a[1]), Array(a.dropFirst(3))) ? 0 : 1) }
if a.count > 2, a[2] == "partsvars" { exit(try partsVars(URL(fileURLWithPath: a[1]), Array(a.dropFirst(3))) ? 0 : 1) }
if a.count > 2, a[2] == "partsmany" { exit(try partsMany(URL(fileURLWithPath: a[1]), Array(a.dropFirst(3))) ? 0 : 1) }
// figtool file fontnames : families and styles as the file writes them, with how many texts use each. Nothing else of the design.
// figtool file partkeys : how many components and sets carry which marks of a library, by whether a page of the file shows them. Only numbers.
if a.count > 2, a[2] == "partkeys" { let g = try Engine(URL(fileURLWithPath: a[1])), s = g.scene, shown = Set(s.pages); var n: [String: Int] = [:]
  for i in 0..<s.total() where !s.isGone(i) && ["SYMBOL", "FRAME"].contains(s.kind(i)) { let f = (try? s.fields(i, ["componentKey", "key", "publishID", "publishFile", "sharedSymbolReference", "isStateGroup"])) ?? [:]; guard s.kind(i) == "SYMBOL" || f["isStateGroup"] != nil else { continue }
    var k = i, d = 0; while !shown.contains(k), let q = s.parent(k), d < 200 { k = q; d += 1 }; n["\(s.kind(i)) \(shown.contains(k) ? "on a page" : "elsewhere"): \(f.keys.filter { $0 != "isStateGroup" }.sorted().joined(separator: " "))", default: 0] += 1 }
  for (k, v) in n.sorted(by: { $0.value > $1.value }) { print(v, k) }; exit(0) }
// figtool file ids : how many numbers its ids start with, and how long finding them takes.
if a.count > 2, a[2] == "ids" { let g = try Engine(URL(fileURLWithPath: a[1])), t = Date(), l = g.scene.idNumbers(); print("\(l.count) numbers in \(Int(Date().timeIntervalSince(t) * 1000)) ms, up to \(l.max() ?? 0), layers up to \((0..<g.scene.total()).map { g.scene.guid(of: $0) >> 32 }.max() ?? 0)"); exit(0) }
if a.count > 2, a[2] == "fontnames" { let g = try Engine(URL(fileURLWithPath: a[1])), s = g.scene; var n: [String: Int] = [:]; for i in 0..<s.total() where s.kind(i) == "TEXT" && !s.isGone(i) { if let f = s.fontNames(i) { n[f, default: 0] += 1 } }; for (k, v) in n.sorted(by: { ($1.value, $0.key) < ($0.value, $1.key) }).prefix(60) { print(v, k) }; g.stop(); exit(0) }
if a.count > 2, a[2] == "lessontest" { exit(try lessonTest(URL(fileURLWithPath: a[1])) ? 0 : 1) }
if a.count > 2, a[2] == "idstest" { exit(try idsTest(URL(fileURLWithPath: a[1])) ? 0 : 1) }
if a.count > 2, a[2] == "partsbig" { exit(try partsBig(URL(fileURLWithPath: a[1]), a.count > 3 ? Int(a[3]) ?? 1 : 1, record: a.count > 4 ? Int(a[4]) : nil) ? 0 : 1) }
if a.count > 2, a[2] == "partsreal" { try partsReal(URL(fileURLWithPath: a[1])); exit(0) }
if a.count > 2, a[2] == "partscheck" { exit(try partsCheck(URL(fileURLWithPath: a[1]), Array(a.dropFirst(3))) ? 0 : 1) }
if a.count > 2, let i = ["partscheck1", "partscheck2", "partscheck3"].firstIndex(of: a[2]) { exit(try partsCheck(URL(fileURLWithPath: a[1]), [], part: i + 1) ? 0 : 1) }     // the three thirds of partscheck
if a.count > 2, a[2] == "ownwords" { exit(try ownWords(URL(fileURLWithPath: a[1])) ? 0 : 1) }
if a.count > 2, a[2] == "nesttest" { exit(try nestTest(URL(fileURLWithPath: a[1])) ? 0 : 1) }
if a.count > 2, a[2] == "suggestbig" { try suggestBig(URL(fileURLWithPath: a[1])); exit(0) }
if a.count > 2, a[2] == "updatebig" { try updateBig(URL(fileURLWithPath: a[1])); exit(0) }
if a.count > 2, a[2] == "nestbig" { try nestBig(URL(fileURLWithPath: a[1])); exit(0) }
if a.count > 2, a[2] == "slottest" { exit(try slotTest(URL(fileURLWithPath: a[1])) ? 0 : 1) }
if a.count > 2, a[2] == "insidetest" { exit(try insideTest(URL(fileURLWithPath: a[1])) ? 0 : 1) }
if a.count > 3, a[2] == "insidebig" { try insideBig(URL(fileURLWithPath: a[1]), URL(fileURLWithPath: a[3])); exit(0) }
if a.count > 2, a[2] == "replacetest" { try replaceTest(URL(fileURLWithPath: a[1])); exit(0) }; if a.count > 2, a[2] == "replacememory" { try replaceMemory(URL(fileURLWithPath: a[1]), Array(a[3...])); exit(0) }
if a.count > 4, a[2] == "toolspeed" { try toolSpeed(URL(fileURLWithPath: a[1]), Array(a[3...])); exit(0) }
if a.count > 3, a[2] == "playtiles" { try playTiles(URL(fileURLWithPath: a[1]), Int(a[3])!, a.count > 4 ? a[4] : nil); exit(0) }
if a.count > 2, a[2] == "threads" { threadsCheck(); exit(0) }
if a.count > 2, a[2] == "patternthreads" { print(try Engine(URL(fileURLWithPath: a[1])).patternsMatch() ? "pass patterns drawn on several threads" : "FAIL patterns drawn on several threads"); exit(0) }
if a.count > 5, a[2] == "edgesat" { try edgesAt(URL(fileURLWithPath: a[1]), Int(a[3])!, CGFloat(Double(a[4])!), CGFloat(Double(a[5])!), a.count > 6 ? CGFloat(Double(a[6])!) : 4); exit(0) }
if a.count > 6, a[2] == "whydiffer" { try whyDiffer(URL(fileURLWithPath: a[1]), Int(a[3])!, Int(a[4])!, CGFloat(Double(a[5])!), CGFloat(Double(a[6])!), a.count > 7 ? a[7] : nil); exit(0) }
if a.count > 7, a[2] == "spin" { try spin(URL(fileURLWithPath: a[1]), Int(a[3])!, Double(a[4])!, a[5...].map { Double($0)! }); exit(0) }
if a.count > 4, a[2] == "quickcheck" { try quickCheck(URL(fileURLWithPath: a[1]), Int(a[3])!, Int(a[4])!, a.count > 5 ? Int(a[5])! : 6, a.count > 6 ? a[6] : nil); exit(0) }
if a.count > 4, a[2] == "tilesurvey" { try tileSurvey(URL(fileURLWithPath: a[1]), Int(a[3])!, Int(a[4])!, a.count > 5 ? Int(a[5])! : 12, a.count > 6 ? a[6] : nil); exit(0) }
if a.count > 4, a[2] == "screens" { try screenSurvey(URL(fileURLWithPath: a[1]), Int(a[3])!, Int(a[4])!, a.count > 5 ? Int(a[5])! : 3); exit(0) }
if a.count > 4, a[2] == "drawspeed" { try drawSpeed(URL(fileURLWithPath: a[1]), Int(a[3])!, Int(a[4])!, a.count > 5 ? Int(a[5])! : 2); exit(0) }
if a.count > 4, a[2] == "plaincheck" { try plainCheck(URL(fileURLWithPath: a[1]), Int(a[3])!, Int(a[4])!, a.count > 5 ? Int(a[5])! : 6); exit(0) }
if a.count > 6, a[2] == "drawsum" { try drawSum(URL(fileURLWithPath: a[1]), Int(a[3])!, Int(a[4])!, Int(a[5])!, a[6]); exit(0) }
if a.count > 3, a[1] == "pictures" { try pictures(a[2], a[3], a.count > 4 ? a[4] : nil); exit(0) }   // figtool pictures one.png other.png [out.png]
if a.count > 2, a[1] == "damage" { try damage(a[2], a.count > 3 ? a[3] : nil) }   // figtool damage folder
if a.count > 3, a[2] == "endure" { try endure(URL(fileURLWithPath: a[1]), Int(a[3])!) }
if a.count > 2, a[2] == "listwait" { try listwait(URL(fileURLWithPath: a[1])) }
if a.count > 3, a[2] == "tiles" { try Harness(URL(fileURLWithPath: a[1])).open(Int(a[3])!, probe: a.count > 4) }   // figtool file tiles page [probe]
if a.count > 3, a[2] == "diff" { try compare(a[1], a[3]); exit(0) }   // figtool file diff other
if a.count > 3, a[2] == "speed" { try speed(URL(fileURLWithPath: a[1]), a[3], a.count > 4 ? Int(a[4])! : 6); exit(0) }   // figtool file speed open|pages|...: see speed.swift
let zip = try Archive(URL(fileURLWithPath: a[1]))
guard let canvas = try zip.view("canvas.fig") else { fatalError("no canvas.fig in archive") }
let doc = try FigDocument(canvas: canvas), scene = try Scene(doc)
print("open:", ms(t))
try textTool(a, zip, doc, scene); try styleTool(a, zip, doc, scene)
if a.count > 2, a[2] == "outline" {   // figtool file outline : one checksum over what the first pass found
  var h: UInt64 = 14695981039346656037; func add(_ v: UInt64) { h = (h ^ v) &* 1099511628211 }
  for (i, n) in scene.heads.enumerated() { add(n.guid); add(n.parent); add(UInt64(n.type)); for b in n.order.utf8 { add(UInt64(b)) }; for b in n.name.utf8 { add(UInt64(b)) }; add(UInt64(doc.nodes[i].lowerBound)); add(UInt64(doc.nodes[i].upperBound)) }
  for b in doc.blobs { add(UInt64(b.lowerBound)); add(UInt64(b.upperBound)) }
  print("nodes", doc.nodes.count, "blobs", doc.blobs.count, "checksum", String(h, radix: 16), "pages", scene.pages); exit(0) }
if a.count > 2, ["find", "findcheck", "library"].contains(a[2]) { browse(a, scene); exit(0) }
if a.count > 2, try Arranging(zip, doc, scene).run(a) { exit(0) }   // figtool file arrangetest page out.fig [rounds] | pastetest page out.fig other.fig
if a.count > 2, try LayoutCheck(zip: zip, doc: doc, scene: scene).run(a) { exit(0) }   // figtool file layoutsurvey | layouttest ...
if a.count > 2, try handover(a, zip, scene) { exit(0) }   // specs, saved, exports: see handover.swift
if a.count > 2, try looks(doc, scene, zip, Array(a[2...])) { exit(0) }   // screens, emoji, paintkinds, patterncheck, closeup: see looks.swift
if a.count > 2, a[2] == "roughtest" { try NetworkCheck.rough(scene, zip); exit(0) }
if a.count > 2, a[2] == "vectorsurvey" { if a.count > 3 { for i in a[3...] { try NetworkCheck.show(scene, zip, Int(i)!) } } else { try NetworkCheck.survey(scene, zip) }; exit(0) }   // figtool file vectorsurvey : every vector read, written again and drawn, compared with the file
if a.count > 2, a[2] == "insidesurvey" { try insideSurvey(scene); exit(0) }
if a.count > 2, a[2] == "partsurvey" { try partSurvey(scene); exit(0) }
if a.count > 2, a[2] == "used" { try used(doc, scene); exit(0) }
if a.count > 2, a[2] == "varuse" { try variableUse(doc, scene); exit(0) }
if a.count > 2, a[2] == "formulas" { try formulaSurvey(doc, scene); exit(0) }
if a.count > 2, a[2] == "modes" { try modeSurvey(doc, scene); exit(0) }
if a.count > 4, a[2] == "modestest" { exit(try modesTest(doc, scene, URL(fileURLWithPath: a[1]), pages: a[3], out: URL(fileURLWithPath: a[4])) ? 0 : 1) }
if a.count > 2, a[2] == "sizesurvey" { try sizeSurvey(doc, scene, zip); exit(0) }
if a.count > 3, a[2] == "scaletest" { try scaleTest(scene, zip, Int(a[3])!, a.count > 4 ? Int(a[4])! : 6); exit(0) }
if a.count > 2, a[2] == "extras" { try extras(doc, scene); exit(0) }
if a.count > 2, a[2] == "prototypes" { try prototypeSurvey(doc, scene); exit(0) }
if a.count > 2, a[2] == "playfields" { try playFields(doc, scene); exit(0) }
if a.count > 2, a[2] == "actionshapes" { try actionShapes(doc, scene); exit(0) }
if a.count > 2, a[2] == "survey" { try survey(doc, scene); exit(0) }
if a.count > 2, a[2] == "fxsurvey" { try effectSurvey(doc); exit(0) }
if a.count > 2, a[2] == "parts" { try parts(scene); exit(0) }
if a.count > 2, a[2] == "rootlook" { try rootLook(scene); exit(0) }
if a.count > 2, a[2] == "styledfill" { try styledFill(scene); exit(0) }
if a.count > 5, a[2] == "draw" { try drawIDs(scene, zip, Array(a[3...])); exit(0) }
if a.count > 3, a[2] == "loose" { try loose(scene, Int(a[3])!); exit(0) }
if a.count > 4, a[2] == "under" { try under(scene, Array(a[3...])); exit(0) }
if a.count > 2, a[2] == "parts2" { try partsMore(scene); exit(0) }
if a.count > 3, a[2] == "pagestest" { try pagesTest(zip, doc, scene, a[3]); exit(0) }
if a.count > 3, a[2] == "keeptest" { try keepTest(a[1], zip, doc, scene, a[3]); exit(0) }
if a.count > 4, a[2] == "copykeeptest", let n = Int(a[3]) { try copyKeepTest(a[1], zip, scene, n, a[4]); exit(0) }
if a.count > 3, a[2] == "pickertest" { try pickerTest(a[1], a[3]); exit(0) }
if a.count > 3, a[2] == "painttest" { try paintTest(zip, doc, scene, a[3]); exit(0) }
if a.count > 3, a[2] == "blobs" { blobs(doc, a[3...].compactMap(Int.init)); exit(0) }
if a.count > 2, a[2] == "samples" { try samples(doc, scene); exit(0) }
if a.count > 2, a[2] == "growbig" { try growBig(URL(fileURLWithPath: a[1])); exit(0) }
if a.count > 2, a[2] == "fillsurvey" { try FillSurvey.run(scene).forEach { print($0) }; exit(0) }
if a.count > 2, a[2] == "slotwhy" { try slotWhy(scene); exit(0) }
if a.count > 2, a[2] == "gaps" { try gaps(doc, scene); exit(0) }
if a.count > 3, a[2] == "findlayers" { try find(doc, a[3]); exit(0) }
if a.count < 4 { for (n, i) in scene.pages.enumerated() { print(n, scene.heads[i].name) }; exit(0) }
if a[2] == "schema" { showSchema(doc, Array(a[3...])); exit(0) }
if a[2] == "shot" { try shots(scene, zip, Array(a[3...])); exit(0) }
if a[2] == "look" { try look(scene, Array(a[3...])); exit(0) }
if a[2] == "thumb" { try thumb(scene, zip, Int(a[3])!, a[4]); exit(0) }
if a[2] == "fidelity" { try fidelity(scene, zip, Int(a[3])!); exit(0) }
if a[2] == "fuzz" {   // figtool file fuzz rounds : damaged copies, in memory, must be refused or drawn, never crash
  var rng = SystemRandomNumberGenerator(), refused = 0, drawn = 0, late = 0
  func attempt(_ canvas: Data) {
    do {
      let d = try FigDocument(canvas: canvas), s = try Scene(d), p = Painter(s, zip); drawn += 1
      for n in s.pages.indices.prefix(2) { do { let page = try s.page(n); _ = p.render(page, CGRect(x: -2000, y: -2000, width: 8000, height: 8000), scale: 0.05) } catch { late += 1 } }
    } catch { refused += 1 } }
  func id(_ def: String, _ f: String) -> [UInt8] { var v = doc.schema.defs[doc.schema.index[def]!].fields.first { $0.name == f }!.id, o: [UInt8] = []; repeat { let b = UInt8(v & 127); v >>= 7; o.append(v > 0 ? b | 128 : b) } while v > 0; return o }
  // Overrides inside overrides, far deeper than any real file.
  let step = id("NodeChange", "symbolData") + id("SymbolData", "symbolOverrides") + [1]
  for depth in [200, 400, 100_000] { var deep: [UInt8] = []; for _ in 0..<depth { deep += step }; deep += [0]; for _ in 0..<depth { deep += [0, 0] }
    doc.edits = [doc.nodes.count / 2: Data(deep)]; attempt(try doc.encodeCanvas()); print("depth", depth, "refused so far:", refused) }
  doc.edits = [:]; let good = try doc.encodeCanvas()
  for k in 0..<Int(a[3])! {
    if k % 4 == 0 { attempt(good.prefix(Int.random(in: 0..<good.count, using: &rng))); continue }
    if k % 4 == 1 { var c = good; for _ in 0..<3 { c[Int.random(in: 12..<c.count, using: &rng)] = .random(in: 0...255, using: &rng) }; attempt(c); continue }
    doc.edits = [:]
    for _ in 0..<(k % 4 == 2 ? 1 : 40) { let i = Int.random(in: 0..<doc.nodes.count, using: &rng); var n = doc.message.subdata(in: doc.nodes[i]); n[Int.random(in: 0..<n.count, using: &rng)] = .random(in: 0...255, using: &rng); doc.edits[i] = n }
    attempt(try doc.encodeCanvas())
  }
  print("refused:", refused, "opened:", drawn, "pages refused:", late); exit(0) }
if a[2] == "tree" {   // figtool file tree page layer child depth-limit
  let q = try scene.page(Int(a[3])!).children[Int(a[4])!].children[Int(a[5])!].children[Int(a[6])!]
  func show(_ n: Node, _ d: Int) {
    let f = (n.p.fills ?? []).map { "t\($0.type)\($0.visible ? "" : "-off") " + $0.color.map { String(format: "%.2f", Double($0)) }.joined(separator: ",") }
    print(String(repeating: "  ", count: d), "#\(n.index)", n.p.type ?? "?", "'\(n.p.name ?? "")'", n.p.visible == false ? "HIDDEN" : "", n.p.size.map { "\(Int($0.width))x\(Int($0.height))" } ?? "", f)
    if n.p.visible != false { for k in n.children { show(k, d + 1) } } }
  show(q, 0); exit(0)
}
if a[2] == "edittest" {   // figtool file edittest nodeIndex out.fig
  let i = Int(a[3])!, n = try scene.layer(i), before = n.p
  try scene.edit(n, .move(CGPoint(x: 123.5, y: -7))); try scene.edit(n, .opacity(0.25)); try scene.edit(n, .rename("Edited ✓")); try scene.edit(n, .fill([1, 0, 0, 1]))
  try scene.export(from: zip, to: URL(fileURLWithPath: a[4]))
  let z2 = try Archive(URL(fileURLWithPath: a[4])), d2 = try FigDocument(canvas: z2.read("canvas.fig")!), s2 = try Scene(d2), m = try s2.layer(i)
  print("before:", before.name ?? "", before.transform!.tx, before.transform!.ty, before.opacity ?? 1)
  print("after reopen:", m.p.name ?? "", m.p.transform!.tx, m.p.transform!.ty, m.p.opacity ?? 1, m.p.fills?.first?.color ?? [])
  var changed = 0; for k in d2.nodes.indices where d2.message[d2.nodes[k]] != doc.message[doc.nodes[k]] { changed += 1 }
  print("layers:", d2.nodes.count, "of", doc.nodes.count, "| layers whose bytes changed:", changed, "| files in archive:", z2.entries.count, "of", zip.entries.count)
  exit(0) }
if a[2] == "toolstest" {   // figtool file toolstest nodeIndex out.fig : every editing tool, then reopen
  let i = Int(a[3])!, n = try scene.layer(i), n0 = (n.p.fills ?? []).count, k0 = (n.p.strokes ?? []).count
  let turn = CGAffineTransform(rotationAngle: .pi / 6).concatenating(CGAffineTransform(translationX: 40, y: 50))
  for e: Edit in [.transform(turn), .radius(12), .paint(.fills, .add), .paint(.fills, .color(n0, [0, 0.5, 1])), .paint(.fills, .opacity(n0, 0.5)), .paint(.fills, .visible(n0, false)), .paint(.strokes, .add), .strokeWeight(3)] { try scene.edit(n, e) }
  try scene.export(from: zip, to: URL(fileURLWithPath: a[4]))
  let d2 = try FigDocument(canvas: Archive(URL(fileURLWithPath: a[4])).read("canvas.fig")!), m = try Scene(d2).layer(i).p, f = m.fills ?? []
  func near(_ x: CGFloat, _ y: CGFloat) -> Bool { abs(x - y) < 0.001 }
  print("rotation:", near(m.transform!.b, turn.b) && near(m.transform!.tx, 40), "| radius:", m.radii ?? [], "| fills:", n0, "->", f.count, "| new fill:", f.last.map { near($0.color[1], 0.5) && near($0.opacity, 0.5) && !$0.visible } ?? false, "| strokes:", k0, "->", m.strokes?.count ?? 0, "weight", m.strokeWeight ?? 0)
  try scene.edit(n, .paint(.fills, .remove(n0))); print("remove fill:", (n.p.fills ?? []).count == n0)
  var changed = 0; for k in d2.nodes.indices where d2.message[d2.nodes[k]] != doc.message[doc.nodes[k]] { changed += 1 }; print("layers changed:", changed); exit(0) }
if a[2] == "orders" {   // figtool file orders : which characters layer order keys use
  var used = [Int](repeating: 0, count: 256), first = used, last = used; for h in scene.heads { let k = Array(h.order.utf8); for c in k { used[Int(c)] += 1 }; if let c = k.first { first[Int(c)] += 1 }; if let c = k.last { last[Int(c)] += 1 } }
  func say(_ n: String, _ u: [Int]) { let r = u.indices.filter { u[$0] > 0 }; print(n, r.first ?? 0, "to", r.last ?? 0, "| spaces:", u[32], "| '!':", u[33]) }
  say("any", used); say("first", first); say("last", last); let pg = try scene.page(0); print("lowest on page 0:", pg.children.prefix(3).map { Array(scene.heads[$0.index].order.utf8) }); exit(0) }
if a.count > 4, a[2] == "instancetest" { exit(try InstanceCheck.run(scene, zip, page: Int(a[3])!, out: URL(fileURLWithPath: a[4])) ? 0 : 1) }   // figtool file instancetest page out.fig
if a[2] == "structtest" {   // figtool file structtest page out.fig : add, copy, reorder, remove, undo, reopen
  let pg = try scene.page(Int(a[3])!), before = pg.children.map(\.index), total = doc.nodes.count
  let r = try scene.create("ROUNDED_RECTANGLE", name: "New box", in: pg, frame: CGRect(x: 10, y: 20, width: 300, height: 200)), e = try scene.create("ELLIPSE", name: "New oval", in: pg, frame: CGRect(x: 50, y: 60, width: 80, height: 90))
  print("order after create:", pg.children.suffix(2).map { $0.p.name! })
  _ = try scene.reorder(e, up: false, all: true); print("sent to back:", pg.children.first === e)
  func pick(_ n: Node) -> Node? { for k in n.children { if scene.canCopy(k), k.hasChildren, k.p.type == "FRAME" { return k }; if let h = pick(k) { return h } }; return nil }
  guard let src = pick(pg) else { print("FAIL: no copyable layer on this page"); exit(1) }
  let c = try scene.duplicate(src, offset: CGPoint(x: 5, y: 5))
  func size(_ n: Node) -> Int { n.p.type == "INSTANCE" ? 1 : 1 + n.children.reduce(0) { $0 + size($1) } }
  print("copy has the same layers:", size(src) == size(c), size(c))
  let gone = pg.children.first { $0 !== e && $0 !== r }!, n0 = size(gone), back = try scene.remove(gone); scene.putBack(gone, back); print("remove then undo restores order:", pg.children.contains { $0 === gone })
  _ = try scene.remove(r)
  try scene.export(from: zip, to: URL(fileURLWithPath: a[4]))
  let d2 = try FigDocument(canvas: Archive(URL(fileURLWithPath: a[4])).read("canvas.fig")!), s2 = try Scene(d2), p2 = try s2.page(Int(a[3])!)
  print("reopened: oval at back:", p2.children.first?.p.name == "New oval", "| box removed:", !p2.children.contains { $0.p.name == "New box" }, "| page layers:", before.count, "->", p2.children.count, "| records:", total, "->", d2.nodes.count, "expected", total + 1 + size(c), "| first kept:", n0 > 0)
  let same = (0..<total).allSatisfy { d2.message[d2.nodes[$0]] == doc.message[doc.nodes[$0]] }; print("existing layers byte-identical:", same)
  scene.trim(); try scene.edit(src, .opacity(0.5)); scene.trim(); print("edit survives page change:", try scene.layer(src.index).p.opacity == 0.5); exit(0) }
if a[2] == "vars" {   // how stored paint colours compare with their resolved variables
  var tally: [String: Int] = [:], ex: [String: String] = [:]
  for i in scene.heads.indices { for p in (try scene.paints(i)) { guard let g = p.colorVar else { continue }
    guard let v = scene.variable(g) else { tally["unresolved", default: 0] += 1; continue }
    let rgb = Swift.zip(v, p.color).prefix(3).allSatisfy { abs($0 - $1) < 0.01 }, al = abs(v[3] - p.opacity * p.color[3]) < 0.01
    let k = "rgb \(rgb ? "same" : "DIFF") alpha \(al ? "same" : "DIFF")"; tally[k, default: 0] += 1
    if ex[k] == nil { ex[k] = "var \(g >> 32):\(g & 0xffffffff) \(v) stored \(p.color) x \(p.opacity)" } } }
  print(tally); ex.forEach { print($0, $1) }; exit(0) }
if a[2] == "guid" { for g in a[3...] { let q = g.split(separator: ":").map { UInt64($0)! }, id = q[0] << 32 | q[1]
  if let i = scene.heads.firstIndex(where: { $0.guid == id }) { print(try scene.dump(node: i, skip: ["editInfo", "pluginData"]), "\n") } else { print(g, "not found") } }; exit(0) }
if a[2] == "all" { for i in a[3...] { print("#\(i)", try scene.dump(node: Int(i)!, skip: ["pluginData", "editInfo"]), "\n") }; exit(0) }
if a[2] == "dashes" { dashSurvey(scene, zip); exit(0) }
if a[2] == "values" { fieldValues(scene, Array(a[3...])); exit(0) }
if a[2] == "layoutfacts" { layoutFacts(scene); exit(0) }
if a[2] == "dump" { for i in a[3...] { print("#\(i)", try scene.dump(node: Int(i)!, skip: ["fillGeometry", "strokeGeometry", "derivedTextData", "pluginData", "derivedSymbolData", "editInfo"]), "\n") }; exit(0) }
t = Date(); let page = try scene.page(Int(a[2])!); print("build page:", ms(t), "top-level:", page.children.count)
let painter = Painter(scene, zip)
var region = Painter.bounds(page)
if a.count > 4 { let k = page.children[Int(a[4])!]; print("layer:", k.p.name ?? ""); region = CGRect(origin: .zero, size: k.p.size!).applying(k.p.transform!) }
if a.count > 5 { let o = page.children[Int(a[4])!], k = o.children[Int(a[5])!]
  print("inside:", k.p.name ?? ""); region = CGRect(origin: .zero, size: k.p.size!).applying(k.p.transform!.concatenating(o.p.transform!))
  if a.count > 6 { let j = k.children[Int(a[6])!]; print("inside:", j.p.name ?? ""); region = CGRect(origin: .zero, size: j.p.size!).applying(j.p.transform!.concatenating(k.p.transform!).concatenating(o.p.transform!)) } }
print("region:", region)
if region.isNull || region.isEmpty { print("empty page, nothing to draw"); exit(0) }
let scale = min(2, 1600 / max(region.width, region.height))
for pass in ["first draw:", "second draw:"] {
  painter.skipped = [:]; painter.drawn = 0; t = Date()
  let im = painter.render(page, region, scale: scale)!
  print(pass, ms(t), "layers:", painter.drawn, "not fully supported:", painter.skipped)
  Trace.mark(pass)
  let d = CGImageDestinationCreateWithURL(URL(fileURLWithPath: a[3]) as CFURL, "public.png" as CFString, 1, nil)!
  CGImageDestinationAddImage(d, im, nil); CGImageDestinationFinalize(d)
  if ProcessInfo.processInfo.environment["FIG_ONCE"] != nil { break }   // keep the first picture, to check it matches the second
}
