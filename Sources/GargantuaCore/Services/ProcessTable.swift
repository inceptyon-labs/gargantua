import Darwin
import Foundation

/// Every process's PID and executable path, read through `proc_listpids` and
/// `proc_pidpath`. Processes the caller can't introspect are left out.
enum ProcessTable {
    static func pids() -> [Int32] {
        // Two-pass: query the byte size first, then fill the buffer.
        // `proc_listpids` returns the byte count, not the element count;
        // dividing by the stride yields the PID count.
        let bytes = proc_listpids(UInt32(PROC_ALL_PIDS), 0, nil, 0)
        guard bytes > 0 else { return [] }
        var buffer = [pid_t](repeating: 0, count: Int(bytes) / MemoryLayout<pid_t>.stride)
        let written = buffer.withUnsafeMutableBytes { rawBuffer -> Int32 in
            proc_listpids(UInt32(PROC_ALL_PIDS), 0, rawBuffer.baseAddress, Int32(rawBuffer.count))
        }
        guard written > 0 else { return [] }
        let count = Int(written) / MemoryLayout<pid_t>.stride
        return Array(buffer.prefix(count))
    }

    /// `PROC_PIDPATHINFO_MAXSIZE` from `<sys/proc_info.h>` (4 × MAXPATHLEN).
    /// The constant isn't surfaced to Swift, so it's hardcoded here.
    private static let pidPathInfoMaxSize: Int = 4 * 1024

    static func executablePath(for pid: Int32) -> String? {
        var buffer = [CChar](repeating: 0, count: pidPathInfoMaxSize)
        let written = buffer.withUnsafeMutableBufferPointer { ptr -> Int32 in
            proc_pidpath(pid, ptr.baseAddress, UInt32(ptr.count))
        }
        guard written > 0 else { return nil }
        // Not a Data conversion; decoding a NUL-padded CChar buffer.
        // swiftlint:disable:next optional_data_string_conversion
        let path = String(decoding: buffer.prefix { $0 != 0 }.map { UInt8(bitPattern: $0) }, as: UTF8.self)
        return path.isEmpty ? nil : path
    }

    /// The path a process was started with, before symlinks are resolved, and its
    /// arguments. Nil for other users' processes.
    static func command(for pid: Int32) -> (executable: String, arguments: [String])? {
        var mib = [CTL_KERN, KERN_PROCARGS2, pid]
        var size = 0
        guard sysctl(&mib, 3, nil, &size, nil, 0) == 0, size > MemoryLayout<Int32>.size else { return nil }
        var buffer = [UInt8](repeating: 0, count: size)
        guard sysctl(&mib, 3, &buffer, &size, nil, 0) == 0, size > MemoryLayout<Int32>.size else { return nil }

        // Layout: argument count, executable path, NUL padding, then the
        // arguments. The environment follows and is never read.
        let count = buffer.withUnsafeBytes { $0.loadUnaligned(as: Int32.self) }
        var rest = buffer[MemoryLayout<Int32>.size ..< size]
        func nextString() -> String {
            let bytes = rest.prefix { $0 != 0 }
            rest = rest.dropFirst(bytes.count + 1)
            // Not a Data conversion; decoding NUL-terminated bytes.
            // swiftlint:disable:next optional_data_string_conversion
            return String(decoding: bytes, as: UTF8.self)
        }
        let executable = nextString()
        rest = rest.drop { $0 == 0 }
        var arguments: [String] = []
        while arguments.count < Int(count), !rest.isEmpty { arguments.append(nextString()) }
        return (executable, arguments)
    }

    static func workingDirectory(for pid: Int32) -> String? {
        var info = proc_vnodepathinfo()
        let size = Int32(MemoryLayout<proc_vnodepathinfo>.size)
        guard proc_pidinfo(pid, PROC_PIDVNODEPATHINFO, 0, &info, size) == size else { return nil }
        let path = withUnsafeBytes(of: info.pvi_cdir.vip_path) { raw in
            // swiftlint:disable:next optional_data_string_conversion
            String(decoding: raw.prefix { $0 != 0 }, as: UTF8.self)
        }
        return path.isEmpty ? nil : path
    }

    /// Executable paths of running processes whose file name equals `name`, case-insensitively.
    static func executablePaths(named name: String) -> [String] {
        let needle = name.lowercased()
        return pids().compactMap { pid -> String? in
            guard pid > 0, let path = executablePath(for: pid),
                  (path as NSString).lastPathComponent.lowercased() == needle else { return nil }
            return path
        }
    }
}
