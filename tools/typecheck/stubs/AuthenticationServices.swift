import Foundation
import UIKit
public typealias ASPresentationAnchor = UIWindow
@MainActor public protocol ASWebAuthenticationPresentationContextProviding: NSObjectProtocol { func presentationAnchor(for session: ASWebAuthenticationSession) -> ASPresentationAnchor }
public class ASWebAuthenticationSession: NSObject { 
 public typealias CompletionHandler = (URL?, Error?) -> Void
 public init(url: URL, callbackURLScheme: String?, completionHandler: @escaping CompletionHandler) {}
 public weak var presentationContextProvider: ASWebAuthenticationPresentationContextProviding?
 @discardableResult public func start() -> Bool { true }; public func cancel() {} }
