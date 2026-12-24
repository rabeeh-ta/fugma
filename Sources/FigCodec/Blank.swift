import Foundation

/// Makes a new design from nothing: a .fig with one empty page.
public enum Blank {
  private static let mark = "\"made_with\":\"Fugma\""
  /// The small note beside the design. Files that carry it were started here, so saving may replace them.
  static func note(_ name: String) throws -> Data {
    let n = String(decoding: try JSONEncoder().encode(name), as: UTF8.self)
    // The number keeps two new designs apart: unsaved work is matched to the file it was made on.
    // Figma refuses the whole file when the picture, its size or the export date is missing.
    let f = ISO8601DateFormatter(); f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
    return Data("{\"client_meta\":{\"background_color\":{\"r\":0.93,\"g\":0.93,\"b\":0.93,\"a\":1},\"thumbnail_size\":{\"width\":400,\"height\":300},\"render_coordinates\":{\"x\":0,\"y\":0,\"width\":1600,\"height\":1200}},\"file_name\":\(n),\"developer_related_links\":[],\"exported_at\":\"\(f.string(from: Date()))\",\(mark),\"id\":\"\(UUID().uuidString)\"}".utf8)
  }
  /// The picture that goes with a design: an empty page, 400 by 300.
  static let picture = Data(base64Encoded: "iVBORw0KGgoAAAANSUhEUgAAAZAAAAEsCAAAAADI3LoeAAABrUlEQVR42u3RAQ0AAAzCMPx7xQM2/qSTsKY6VSwAIiBABASIgAARECACIiBABASIgAARECACIiBABASIgAARECACIiBABASIgAARECACIiBABASIgAARECACIiBABASIgAARECACIiBABASIgAARECACIiBABASIgAARECACIiBABASIgAARECACIiBABASIgAARECACAkRABASIgAARECACAkRABASIgAARECACAkRABASIgAARECACAkRABASIgAARECACAkRABASIgAARECACAkRABASIgAARECACAkRABASIgAARECACAkRABASIgAARECACAkRABASIgAARECACAkRAgAiIgAARECACAkRAgAiIgAARECACAkRAgAiIgAARECACAkRAgAiIgAARECACAkRAgAiIgAARECACAkRAgAiIgAARECACAkRAgAiIgAARECACAkRAgAiIgAARECACAkRAgAiIgAARECACAkRAgAgIEAuACAgQAQEiIEAEBIiACAgQAQEiIEAEBIiACAgQAQEiIEAEBIiACAgQAQEiIEAEBIiACAgQAfnbAEk/Dy9zzF0OAAAAAElFTkSuQmCC")!
  static func made(_ a: Archive) -> Bool { a.entries["meta.json"] != nil && ((try? a.read("meta.json")).flatMap { $0 }).map { $0.count < 1 << 20 && $0.range(of: Data(mark.utf8)) != nil } == true }

  static func canvas(page: String) throws -> Data {
    let schema = try Schema(inflateRaw(BlankFormat.packed, most: 16 << 20))
    func id(_ def: String, _ f: String) throws -> Int { guard let i = schema.index[def], let k = schema.defs[i].fields.first(where: { $0.name == f }) else { throw FigError.badSchema(f) }; return k.id }
    func w(_ f: (inout Writer) -> Void) -> Data { var x = Writer(); f(&x); return x.d }
    func record(_ def: String, _ l: [(String, Data)]) throws -> Data { var o = Writer(); for (k, v) in l { o.uint(try id(def, k)); o.d.append(v) }; o.uint(0); return o.d }
    let one = w { $0.float(1) }, still = w { for v in [1, 0, 0, 0, 1, 0] as [CGFloat] { $0.float(v) } }, gray = w { for v in [0.93, 0.93, 0.93, 1] as [CGFloat] { $0.float(v) } }
    func node(_ local: Int, _ type: String, _ name: String, _ at: String?, visible: Bool = true, _ more: [(String, Data)] = []) throws -> Data {
      let t = try id("NodeType", type)
      return try record("NodeChange", [("guid", w { $0.uint(0); $0.uint(local) }), ("phase", Data([0]))] + (at.map { a in [("parentIndex", w { $0.uint(0); $0.uint(0); $0.string(a) })] } ?? [])
        + [("type", w { $0.uint(t) }), ("name", w { $0.string(name) }), ("visible", Data([visible ? 1 : 0])), ("opacity", one), ("transform", still)] + more) }
    let nodes = [try node(0, "DOCUMENT", "Document", nil),
                 try node(1, "CANVAS", page, "!", [("backgroundOpacity", one), ("backgroundColor", gray), ("backgroundEnabled", Data([1]))]),
                 // Every file made elsewhere has this hidden page for things the program keeps for itself.
                 try node(2, "CANVAS", "Internal Only Canvas", "~", visible: false, [("internalOnly", Data([1]))])]
    let kind = try id("MessageType", "NODE_CHANGES")
    let body = try record("Message", [("type", w { $0.uint(kind) }), ("sessionID", Data([0])), ("ackID", Data([0])), ("nodeChanges", nodes.reduce(w { $0.uint(nodes.count) }, +)), ("blobs", Data([0]))])
    var out = Data("fig-kiwi".utf8); func put(_ v: Int) { for s in 0..<4 { out.append(UInt8(truncatingIfNeeded: v >> (8 * s))) } }
    put(Int(BlankFormat.version)); put(BlankFormat.packed.count); out += BlankFormat.packed; let z = try zstd(body); put(z.count); out += z; return out
  }
  /// Writes a new design to disk.
  public static func write(to url: URL, page: String = "Page 1") throws {
    let files = [("canvas.fig", try canvas(page: page)), ("thumbnail.png", picture), ("meta.json", try note(url.deletingPathExtension().lastPathComponent))]
    var out = Data(), list = Data(); func put(_ d: inout Data, _ v: Int, _ n: Int) { for s in 0..<n { d.append(UInt8(truncatingIfNeeded: v >> (8 * s))) } }
    for (name, body) in files {
      var sum = Checksum(); sum.add(body); let at = out.count, path = Data(name.utf8)
      func common(_ d: inout Data) { for (v, n) in [(20, 2), (0x800, 2), (0, 2), (0, 2), (0x5C21, 2), (sum.value, 4), (body.count, 4), (body.count, 4), (path.count, 2), (0, 2)] { put(&d, v, n) } }
      put(&out, 0x04034b50, 4); common(&out); out += path + body
      put(&list, 0x02014b50, 4); put(&list, 20, 2); common(&list); for (v, n) in [(0, 2), (0, 2), (0, 2), (0, 4), (at, 4)] { put(&list, v, n) }; list += path
    }
    let start = out.count; out += list
    for (v, n) in [(0x06054b50, 4), (0, 4), (files.count, 2), (files.count, 2), (list.count, 4), (start, 4), (0, 2)] { put(&out, v, n) }
    try out.write(to: url, options: .atomic)
  }
}
extension Archive {
  /// Started in this app rather than exported by a designer.
  public var own: Bool { Blank.made(self) }
}
