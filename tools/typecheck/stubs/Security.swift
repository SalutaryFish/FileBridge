@_exported import Foundation
public typealias CFDictionary = [String: Any]; public typealias CFData = Data; public typealias CFTypeRef = Any; public typealias CFString = String
public typealias OSStatus = Int32
public let kSecClass = "", kSecClassGenericPassword = "", kSecAttrService = "", kSecAttrAccount = "", kSecValueData = "", kSecAttrAccessible = "", kSecAttrAccessibleWhenUnlockedThisDeviceOnly = "", kSecReturnData = "", kSecAttrKeyType = "", kSecAttrKeyTypeRSA = "", kSecAttrKeyClass = "", kSecAttrKeyClassPublic = ""
public let errSecSuccess: OSStatus = 0
@discardableResult public func SecItemDelete(_ q: CFDictionary) -> OSStatus { 0 }
public func SecItemAdd(_ q: CFDictionary, _ r: UnsafeMutablePointer<CFTypeRef?>?) -> OSStatus { 0 }
public func SecItemCopyMatching(_ q: CFDictionary, _ r: UnsafeMutablePointer<CFTypeRef?>?) -> OSStatus { 0 }
public class SecKey {}
public struct SecKeyAlgorithm { public static let rsaSignatureMessagePKCS1v15SHA256 = SecKeyAlgorithm() }
public func SecKeyCreateWithData(_ d: CFData, _ a: CFDictionary, _ e: UnsafeMutablePointer<Any?>?) -> SecKey? { nil }
public func SecKeyVerifySignature(_ k: SecKey, _ a: SecKeyAlgorithm, _ d: CFData, _ s: CFData, _ e: UnsafeMutablePointer<Any?>?) -> Bool { true }
