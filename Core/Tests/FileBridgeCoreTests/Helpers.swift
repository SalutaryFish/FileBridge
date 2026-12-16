import XCTest

// XCTest's own checks take autoclosures, which cannot contain `await`. These take plain values.
func eq<T: Equatable>(_ a: T, _ b: T, _ m: String = "", file: StaticString = #filePath, line: UInt = #line) { XCTAssertEqual(a, b, m, file: file, line: line) }
func yes(_ v: Bool, _ m: String = "", file: StaticString = #filePath, line: UInt = #line) { XCTAssertTrue(v, m, file: file, line: line) }
func no(_ v: Bool, _ m: String = "", file: StaticString = #filePath, line: UInt = #line) { XCTAssertFalse(v, m, file: file, line: line) }
func none<T>(_ v: T?, _ m: String = "", file: StaticString = #filePath, line: UInt = #line) { XCTAssertNil(v, m, file: file, line: line) }
func need<T>(_ v: T?, file: StaticString = #filePath, line: UInt = #line) throws -> T { try XCTUnwrap(v, file: file, line: line) }
