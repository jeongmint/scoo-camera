/// A small cache: keeps the `limit` values used last.
struct Recent<Value> {
    let limit: Int
    private var values: [String: Value] = [:]
    /// Oldest first.
    private(set) var keys: [String] = []

    init(limit: Int) { self.limit = limit }

    subscript(key: String) -> Value? {
        mutating get {
            guard let value = values[key] else { return nil }
            touch(key)
            return value
        }
        set {
            values[key] = newValue
            guard newValue != nil else { return keys.removeAll { $0 == key } }
            touch(key)
            while keys.count > limit { values[keys.removeFirst()] = nil }
        }
    }

    mutating func removeAll() {
        values = [:]
        keys = []
    }

    private mutating func touch(_ key: String) {
        keys.removeAll { $0 == key }
        keys.append(key)
    }
}
