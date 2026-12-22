import Foundation
/// Phase timings on stderr when FIG_TRACE is set. Costs one branch otherwise.
public enum Trace {
  static let on = ProcessInfo.processInfo.environment["FIG_TRACE"] != nil
  static let start = DispatchTime.now().uptimeNanoseconds
  public static func mark(_ s: @autoclosure () -> String) {
    guard on else { return }; let start = Self.start
    fputs(String(format: "[%7.1f ms] %@\n", Double(DispatchTime.now().uptimeNanoseconds &- start) / 1e6, s()), stderr)
  }
}
