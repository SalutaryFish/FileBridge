import Foundation
import Dispatch
public enum NWError: Error { case x }
public enum NWEndpoint { 
 public enum Host: ExpressibleByStringLiteral { case name(String); public init(stringLiteral v: String) { self = .name(v) } }
 public struct Port: ExpressibleByIntegerLiteral { public static let any = Port(integerLiteral: 0); public var rawValue: UInt16 { 0 }; public init(integerLiteral v: UInt16) {}; public init?(rawValue: UInt16) {} }
 case hostPort(host: Host, port: Port) }
public class NWParameters { public class var tcp: NWParameters { NWParameters() }; public var requiredLocalEndpoint: NWEndpoint?; public var prohibitedInterfaceTypes: [NWInterface.InterfaceType]?; public var allowLocalEndpointReuse = false }
public final class NWListener: @unchecked Sendable { 
 public enum State { case setup, waiting(NWError), ready, failed(NWError), cancelled }
 public init(using: NWParameters, on: NWEndpoint.Port = .any) throws {}
 public var newConnectionHandler: (@Sendable (NWConnection) -> Void)?
 public var stateUpdateHandler: (@Sendable (State) -> Void)?
 public var port: NWEndpoint.Port? { nil }
 public func start(queue: DispatchQueue) {}; public func cancel() {} }
public final class NWConnection: @unchecked Sendable {
 public class ContentContext { public static let defaultMessage = ContentContext(), finalMessage = ContentContext() }
 public enum SendCompletion { case contentProcessed(@Sendable (NWError?) -> Void), idempotent }
 public func start(queue: DispatchQueue) {}; public func cancel() {}
 public func receive(minimumIncompleteLength: Int, maximumLength: Int, completion: @escaping @Sendable (Data?, ContentContext?, Bool, NWError?) -> Void) {}
 public func send(content: Data?, contentContext: ContentContext = .defaultMessage, isComplete: Bool = true, completion: SendCompletion) {} }

public class NWInterface { public enum InterfaceType { case cellular, wifi } }
