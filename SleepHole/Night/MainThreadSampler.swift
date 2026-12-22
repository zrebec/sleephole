#if DEBUG   // B65 (15j): evidence for the owner and Opus – never part of Release / TestFlight builds
import Darwin
import Foundation
import SleepCore

/// A tiny sampling profiler for the app's MAIN thread. Called from a background thread, it suspends the main thread for a
/// few microseconds, reads its registers, walks the frame-pointer chain with `vm_read_overwrite` (a bad pointer returns an
/// error instead of crashing) and resumes it – `thread_resume` ALWAYS, on every exit. While the main thread is suspended
/// the code allocates nothing and takes no lock: raw addresses go into a buffer made BEFORE the suspension and are turned
/// into names (`dladdr`) only after the resume.
enum MainThreadSampler {
    /// One symbolicated frame: the image's file name (no path) and the symbol (demangled and shortened).
    struct Frame: Hashable {
        var image: String
        var symbol: String
    }

    static let sampleCount = 40
    static let sampleGap: TimeInterval = 0.025
    static let maxFrames = 64
    static let maxSymbolLength = 70
    /// How many of a sample's innermost frames count for the "top" line.
    static let topDepth = 4
    static let ownImages: Set<String> = ["SleepHole", "SleepHole.debug.dylib"]

    /// The main thread's mach port, taken once ON the main thread at app start. 0 = never captured.
    nonisolated(unsafe) private static var mainPort: mach_port_t = 0

    /// Call once, on the main thread, at app start. The port is kept for the life of the process (a send right).
    @MainActor static func captureMainThread() {
        if mainPort == 0 { mainPort = mach_thread_self() }
    }

    static var isCaptured: Bool { mainPort != 0 }

    // MARK: sampling

    /// `sampleCount` samples of the main thread, `sampleGap` apart, summarised in lines for the track. Blocks the calling
    /// thread for about a second: call it from a background thread. nil on other architectures, before the capture, or
    /// when called ON the main thread (it would suspend itself).
    static func sample(count: Int = sampleCount, gap: TimeInterval = sampleGap) -> [String]? {
        guard let stacks = collect(count: count, gap: gap) else { return nil }
        return summarize(stacks.map { $0.map(symbolicate) })
    }

    /// The raw stacks (addresses, innermost first), one per successful sample.
    static func collect(count: Int, gap: TimeInterval) -> [[UInt]]? {
        #if arch(arm64)
        guard mainPort != 0, pthread_main_np() == 0, count > 0 else { return nil }
        let port = mainPort
        let buffer = UnsafeMutablePointer<UInt>.allocate(capacity: maxFrames)      // allocated before any suspension
        defer { buffer.deallocate() }
        warmUp()
        var stacks: [[UInt]] = []
        stacks.reserveCapacity(count)
        for i in 0..<count {
            let n = captureOne(port: port, into: buffer)
            if n > 0 { stacks.append(Array(UnsafeBufferPointer(start: buffer, count: n))) }
            if i < count - 1 { Thread.sleep(forTimeInterval: gap) }
        }
        return stacks
        #else
        return nil
        #endif
    }

    #if arch(arm64)
    /// Touches the generic / foreign-metadata code of `captureOne` once on the sampler's own thread, so the first real
    /// suspension does not hit the metadata cache's lock or an allocation.
    private static func warmUp() {
        var state = arm_thread_state64_t()
        var count = mach_msg_type_number_t(MemoryLayout<arm_thread_state64_t>.size / MemoryLayout<natural_t>.size)
        _ = withUnsafeMutablePointer(to: &state) {
            $0.withMemoryRebound(to: natural_t.self, capacity: Int(count)) {
                thread_get_state(pthread_mach_thread_np(pthread_self()), thread_state_flavor_t(ARM_THREAD_STATE64), $0, &count)
            }
        }
        var record: (UInt, UInt) = (0, 0)
        var read: vm_size_t = 0
        _ = withUnsafeMutablePointer(to: &record) {
            vm_read_overwrite(mach_task_self_, 0, vm_size_t(16), vm_address_t(UInt(bitPattern: $0)), &read)
        }
    }

    /// Suspends the thread, writes up to `maxFrames` addresses into `buffer`, resumes it. Returns how many (0 = failed).
    /// NOTHING in here allocates or locks: only mach calls on stack variables.
    private static func captureOne(port: mach_port_t, into buffer: UnsafeMutablePointer<UInt>) -> Int {
        guard thread_suspend(port) == KERN_SUCCESS else { return 0 }
        var state = arm_thread_state64_t()
        var stateCount = mach_msg_type_number_t(MemoryLayout<arm_thread_state64_t>.size / MemoryLayout<natural_t>.size)
        let got = withUnsafeMutablePointer(to: &state) {
            $0.withMemoryRebound(to: natural_t.self, capacity: Int(stateCount)) {
                thread_get_state(port, thread_state_flavor_t(ARM_THREAD_STATE64), $0, &stateCount)
            }
        }
        var n = 0
        if got == KERN_SUCCESS {
            buffer[n] = UInt(truncatingIfNeeded: state.__pc)
            n += 1
            // Each frame record is [caller's fp, return address]. (lr is not used: in a non-leaf function it can be stale.)
            var fp = UInt(truncatingIfNeeded: state.__fp)
            var record: (UInt, UInt) = (0, 0)
            while n < maxFrames, fp != 0, fp % 8 == 0 {
                var read: vm_size_t = 0
                let kr = withUnsafeMutablePointer(to: &record) {
                    vm_read_overwrite(mach_task_self_, vm_address_t(fp), vm_size_t(16), vm_address_t(UInt(bitPattern: $0)), &read)
                }
                guard kr == KERN_SUCCESS, read == 16, record.1 != 0 else { break }
                buffer[n] = record.1
                n += 1
                guard record.0 > fp else { break }                      // the chain must climb the stack
                fp = record.0
            }
        }
        thread_resume(port)                                              // ALWAYS, whatever happened above
        return n
    }
    #endif

    // MARK: names

    static func symbolicate(_ address: UInt) -> Frame {
        var info = Dl_info()
        guard address != 0, dladdr(UnsafeRawPointer(bitPattern: address), &info) != 0 else {
            return Frame(image: "?", symbol: "?")
        }
        let image = info.dli_fname.map { String(cString: $0).split(separator: "/").last.map(String.init) ?? "?" } ?? "?"
        let raw = info.dli_sname.map { String(cString: $0) } ?? "?"
        return Frame(image: image, symbol: shorten(demangle(raw)))
    }

    /// Keeps the tail of a long demangled name (the owning function comes last in a closure's name), no more than `maxSymbolLength`.
    static func shorten(_ s: String) -> String {
        let t = s.replacingOccurrences(of: "SleepHole.", with: "")
        return t.count <= maxSymbolLength ? t : "…" + String(t.suffix(maxSymbolLength))
    }

    private static func demangle(_ name: String) -> String {
        guard name.hasPrefix("$s") || name.hasPrefix("_$s") || name.hasPrefix("$S") else { return name }
        return name.withCString { c -> String in
            guard let out = swiftDemangle(c, UInt(strlen(c)), nil, nil, 0) else { return name }
            defer { free(out) }
            return String(cString: out)
        }
    }

    // MARK: the summary

    /// "stack own n=40: A×31, B×9 …" (our image's 8 most frequent symbols) and "stack top n=40: SwiftUI!X×40 …" (the 5 most
    /// frequent frames of any image). A symbol counts once per sample. Every line fits `maxLength`; a list is split across lines.
    static func summarize(_ samples: [[Frame]], maxLength: Int = DiagLog.maxValueLength) -> [String] {
        guard !samples.isEmpty else { return ["stack n=0"] }
        var own: [String: Int] = [:]
        var any: [String: Int] = [:]
        for stack in samples {
            for name in Set(stack.filter { ownImages.contains($0.image) }.map(\.symbol)) { own[name, default: 0] += 1 }
            // the innermost frames only: the run-loop base frames are in every sample and would fill every place
            for name in Set(stack.prefix(topDepth).map { "\($0.image)!\($0.symbol)" }) { any[name, default: 0] += 1 }
        }
        func top(_ d: [String: Int], _ k: Int) -> [String] {
            d.sorted { $0.value != $1.value ? $0.value > $1.value : $0.key < $1.key }.prefix(k).map { "\($0.key)×\($0.value)" }
        }
        return lines(head: "stack own n=\(samples.count):", items: top(own, 8), maxLength: maxLength)
            + lines(head: "stack top n=\(samples.count):", items: top(any, 5), maxLength: maxLength)
    }

    /// `head` and the items joined by ", ", split into several lines (each starting with the head) when too long.
    static func lines(head: String, items: [String], maxLength: Int) -> [String] {
        guard !items.isEmpty else { return [head + " none"] }
        var out: [String] = []
        var line = head
        for item in items {
            let piece = String(item.prefix(max(1, maxLength - head.count - 2)))
            let candidate = line == head ? "\(line) \(piece)" : "\(line), \(piece)"
            if candidate.count > maxLength, line != head { out.append(line); line = "\(head) \(piece)" } else { line = candidate }
        }
        out.append(line)
        return out
    }
}

@_silgen_name("swift_demangle")
private func swiftDemangle(_ mangledName: UnsafePointer<CChar>?, _ length: UInt, _ output: UnsafeMutablePointer<CChar>?,
                           _ outputLength: UnsafeMutablePointer<UInt>?, _ flags: UInt32) -> UnsafeMutablePointer<CChar>?
#endif
