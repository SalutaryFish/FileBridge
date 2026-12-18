import Foundation
import UniformTypeIdentifiers
extension View { public func fileImporter(isPresented: Binding<Bool>, allowedContentTypes: [UTType], onCompletion: @escaping (Result<URL, Error>) -> Void) -> some View { self } }
// The file viewer
public struct AnyView: Prim { public init<V: View>(_ v: V) {} }
extension View { public func onChange<V: Equatable>(of v: V, initial: Bool = false, _ f: @escaping () -> Void) -> some View { self } }
extension View { public func onDisappear(perform a: (() -> Void)? = nil) -> some View { self } }
