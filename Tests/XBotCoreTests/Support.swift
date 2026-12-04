import Foundation

struct TestFailure: Error, CustomStringConvertible {
    var description: String
}

func expect(_ condition: Bool, _ message: String = "", file: String = #fileID, line: Int = #line) throws {
    if !condition {
        throw TestFailure(description: "\(file):\(line) \(message)")
    }
}

func expectEqual<T: Equatable>(_ lhs: T, _ rhs: T, file: String = #fileID, line: Int = #line) throws {
    if lhs != rhs {
        throw TestFailure(description: "\(file):\(line) \(String(describing: lhs)) != \(String(describing: rhs))")
    }
}

func expectNil<T>(_ value: T?, file: String = #fileID, line: Int = #line) throws {
    if value != nil {
        throw TestFailure(description: "\(file):\(line) expected nil, got \(String(describing: value))")
    }
}
