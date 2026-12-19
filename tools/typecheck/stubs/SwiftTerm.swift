import UIKit
public class Terminal { public var cols: Int { 80 }; public var rows: Int { 24 } }
public protocol TerminalViewDelegate: AnyObject {
  func sizeChanged(source: TerminalView, newCols: Int, newRows: Int)
  func setTerminalTitle(source: TerminalView, title: String)
  func hostCurrentDirectoryUpdate(source: TerminalView, directory: String?)
  func send(source: TerminalView, data: ArraySlice<UInt8>)
  func scrolled(source: TerminalView, position: Double)
  func requestOpenLink(source: TerminalView, link: String, params: [String: String])
  func bell(source: TerminalView)
  func clipboardCopy(source: TerminalView, content: Data)
  func iTermContent(source: TerminalView, content: ArraySlice<UInt8>)
  func rangeChanged(source: TerminalView, startY: Int, endY: Int)
}
@MainActor open class TerminalView: UIWindow {
  public init(frame: CGRect) { super.init() }
  public var font: UIFont = UIFont()
  public var nativeBackgroundColor: UIColor = UIColor(red: 0, green: 0, blue: 0, alpha: 1)
  public var nativeForegroundColor: UIColor = UIColor(red: 0, green: 0, blue: 0, alpha: 1)
  public var accessibilityIdentifier: String?
  public weak var terminalDelegate: TerminalViewDelegate?

  public func feed(byteArray: ArraySlice<UInt8>) {}
  public func send(txt: String) {}
  public func feed(text: String) {}
}
