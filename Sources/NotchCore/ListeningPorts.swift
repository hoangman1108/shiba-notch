import Darwin
import Foundation

/// Where `DevServerURL` gets its listeners; tests pass a fixed list.
public protocol ListenerSource: Sendable {
    func listeners() -> [Listener]
}

/// Every TCP socket in LISTEN state on this Mac that the user's processes own, read through
/// libproc: about 8 ms for 1,300 processes, against 140 ms or more for `lsof`. Processes of
/// other users refuse `PROC_PIDLISTFDS` and are skipped, which leaves only system services out.
public struct ListeningPorts: ListenerSource {
    public init() {}

    public func listeners() -> [Listener] {
        var found: [Listener] = []
        var seen = Set<Int>()
        for pid in Self.allPids() {
            let ports = Self.listeningPorts(of: pid).filter { !seen.contains($0) }
            guard !ports.isEmpty else { continue }
            let name = Self.name(of: pid)
            let cwd = Self.cwd(of: pid)
            for port in ports {
                seen.insert(port)
                found.append(Listener(port: port, pid: pid, processName: name, cwd: cwd))
            }
        }
        return found
    }

    private static func allPids() -> [pid_t] {
        let count = proc_listallpids(nil, 0)
        guard count > 0 else { return [] }
        var pids = [pid_t](repeating: 0, count: Int(count) + 64)
        let filled = pids.withUnsafeMutableBytes { buffer in
            proc_listallpids(buffer.baseAddress, Int32(buffer.count))
        }
        return Array(pids.prefix(Int(max(filled, 0)))).filter { $0 > 0 }
    }

    private static func listeningPorts(of pid: pid_t) -> [Int] {
        let size = proc_pidinfo(pid, PROC_PIDLISTFDS, 0, nil, 0)
        guard size > 0 else { return [] }
        let stride = MemoryLayout<proc_fdinfo>.stride
        var fds = [proc_fdinfo](repeating: proc_fdinfo(), count: Int(size) / stride)
        let filled = fds.withUnsafeMutableBytes { buffer in
            proc_pidinfo(pid, PROC_PIDLISTFDS, 0, buffer.baseAddress, Int32(buffer.count))
        }
        guard filled > 0 else { return [] }
        var ports: [Int] = []
        for fd in fds.prefix(Int(filled) / stride)
        where fd.proc_fdtype == UInt32(PROX_FDTYPE_SOCKET) {
            if let port = listeningPort(pid: pid, fd: fd.proc_fd) { ports.append(port) }
        }
        return ports
    }

    private static func listeningPort(pid: pid_t, fd: Int32) -> Int? {
        var info = socket_fdinfo()
        let size = Int32(MemoryLayout<socket_fdinfo>.size)
        guard proc_pidfdinfo(pid, fd, PROC_PIDFDSOCKETINFO, &info, size) == size,
              info.psi.soi_kind == SOCKINFO_TCP,
              info.psi.soi_proto.pri_tcp.tcpsi_state == TSI_S_LISTEN
        else { return nil }
        let raw = UInt16(truncatingIfNeeded: info.psi.soi_proto.pri_tcp.tcpsi_ini.insi_lport)
        let port = Int(UInt16(bigEndian: raw))
        return port > 0 ? port : nil
    }

    private static func name(of pid: pid_t) -> String {
        var buffer = [CChar](repeating: 0, count: Int(MAXCOMLEN) * 2 + 1)
        let length = proc_name(pid, &buffer, UInt32(buffer.count))
        guard length > 0 else { return "" }
        return String(decoding: buffer.prefix(Int(length)).map { UInt8(bitPattern: $0) },
                      as: UTF8.self)
    }

    private static func cwd(of pid: pid_t) -> String {
        var info = proc_vnodepathinfo()
        let size = Int32(MemoryLayout<proc_vnodepathinfo>.size)
        guard proc_pidinfo(pid, PROC_PIDVNODEPATHINFO, 0, &info, size) == size else { return "" }
        return withUnsafeBytes(of: info.pvi_cdir.vip_path) { bytes in
            let path = bytes.prefix { $0 != 0 }
            return String(decoding: path, as: UTF8.self)
        }
    }
}
