import XCTest

extension XCUIElement {
    var playbackSeconds: Int? {
        let segments = label.split(separator: ":")
        let values = segments.compactMap { Int($0) }
        guard values.count == segments.count, (2...3).contains(values.count) else { return nil }
        return values.reduce(0) { $0 * 60 + $1 }
    }
}
