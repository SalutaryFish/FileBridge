import Foundation
public enum LAPolicy { case deviceOwnerAuthenticationWithBiometrics, deviceOwnerAuthentication }
public class LAContext { public init() {}
 public func canEvaluatePolicy(_ p: LAPolicy, error: AutoreleasingUnsafeMutablePointer<NSError?>?) -> Bool { true }
 public func evaluatePolicy(_ p: LAPolicy, localizedReason: String) async throws -> Bool { true } }
public struct AutoreleasingUnsafeMutablePointer<T> {}
