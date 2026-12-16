import Foundation
extension URL { static var applicationSupportDirectory: URL { fatalError() }
  struct BM: OptionSet { let rawValue: Int }
  init(resolvingBookmarkData: Data, options: BM, relativeTo: URL?, bookmarkDataIsStale: inout Bool) throws { fatalError() }
  func startAccessingSecurityScopedResource() -> Bool { true }
  func stopAccessingSecurityScopedResource() {}
  func bookmarkData() throws -> Data { Data() }
}
extension Data.WritingOptions { static var completeFileProtection: Data.WritingOptions { [] } }
struct MDOpt { enum S { case inlineOnlyPreservingWhitespace }; init(interpretedSyntax: S) {} }
extension AttributedString { init(markdown: String, options: MDOpt) throws { self.init(markdown) } }
struct RelStub { enum P { case named }; static func relative(presentation: P) -> RelStub { .init() } }
extension Date { func formatted(_ r: RelStub) -> String { "" } }
