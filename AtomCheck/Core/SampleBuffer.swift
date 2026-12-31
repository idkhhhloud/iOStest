import Foundation

struct SampleBuffer {
    let capacity: Int
    private var storage: [[Double]] = []
    private var cursor = 0
    init(capacity: Int = 240) { self.capacity = max(1, capacity) }

    mutating func append(_ sample: [Double]) {
        guard !sample.isEmpty, sample.allSatisfy(\.isFinite), storage.first?.count ?? sample.count == sample.count
        else { return }
        if storage.count < capacity { storage.append(sample) } else { storage[cursor] = sample }
        cursor = (cursor + 1) % capacity
    }

    var axes: [[Double]] {
        guard let first = storage.first else { return [] }
        let start = storage.count == capacity ? cursor : 0
        return first.indices.map { axis in
            storage.indices.map { storage[($0 + start) % storage.count][axis] }
        }
    }

    static func variance(_ values: [Double]) -> Double {
        guard !values.isEmpty else { return 0 }
        let mean = values.reduce(0, +) / Double(values.count)
        return values.reduce(0) { $0 + ($1 - mean) * ($1 - mean) } / Double(values.count)
    }
}
