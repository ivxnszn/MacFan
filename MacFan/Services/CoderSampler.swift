import Darwin
import Foundation

/// Local process, port, and build sampling. Nothing leaves this Mac.
/// Energy is read with `proc_pid_rusage` v6 and only for processes owned by
/// the current user. Other processes stay listed as unmeasured.
enum CoderSampler {
    static func energySamples() -> [ProcessEnergySample] {
        pids().compactMap { pid in
            guard let name = processName(pid) else { return nil }
            let uid = ownerUID(pid)
            let directory = workingDirectory(pid)
            let root = directory.flatMap(gitRoot(for:))
            guard uid == getuid(), let energy = energyNanojoules(pid) else {
                return ProcessEnergySample(
                    pid: pid,
                    name: name,
                    energyNanojoules: nil,
                    workingDirectory: directory,
                    projectRoot: root,
                    measured: false
                )
            }
            return ProcessEnergySample(
                pid: pid,
                name: name,
                energyNanojoules: energy,
                workingDirectory: directory,
                projectRoot: root,
                measured: true
            )
        }
    }

    static func listeningPorts() -> [ListeningPort] {
        var ports: [ListeningPort] = []
        for pid in pids() {
            guard let name = processName(pid) else { continue }
            let start = startTime(pid) ?? 0
            let uid = ownerUID(pid) ?? UInt32.max
            let project = workingDirectory(pid).flatMap(gitRoot(for:)).map(CoderDiagnostics.projectName(forRoot:))
            for (socketIndex, port) in listeningTCPPorts(pid).enumerated() {
                ports.append(
                    ListeningPort(
                        port: port,
                        pid: pid,
                        processName: name,
                        project: project,
                        startTime: start,
                        ownerUID: uid,
                        socketIndex: socketIndex
                    )
                )
            }
        }
        return ports.sorted { lhs, rhs in
            if lhs.port != rhs.port { return lhs.port < rhs.port }
            return lhs.pid < rhs.pid
        }
    }

    static func terminate(port: ListeningPort) -> Bool {
        guard let observed = startTime(port.pid), let uid = ownerUID(port.pid) else { return false }
        guard CoderDiagnostics.canTerminate(
            ownerUID: uid,
            currentUID: getuid(),
            confirmedStart: port.startTime,
            observedStart: observed
        ) else { return false }
        return kill(port.pid, SIGTERM) == 0
    }

    static func systemWatts(using connection: SMCConnection) -> Double? {
        var readings: [String: Double?] = [:]
        for key in CoderDiagnostics.powerKeys {
            readings[key] = try? connection.readFloat(key: key)
        }
        return CoderDiagnostics.firstLivePower(readings: readings)?.watts
    }

    static func gitRoot(for path: String) -> String? {
        CoderDiagnostics.gitRoot(
            startingAt: path,
            hasGitMarker: { FileManager.default.fileExists(atPath: ($0 as NSString).appendingPathComponent(".git")) },
            parent: { current in
                let parent = (current as NSString).deletingLastPathComponent
                return parent == current ? nil : parent
            }
        )
    }

    private static func pids() -> [pid_t] {
        let count = proc_listallpids(nil, 0)
        guard count > 0 else { return [] }
        var buffer = [pid_t](repeating: 0, count: Int(count))
        let written = proc_listallpids(&buffer, Int32(MemoryLayout<pid_t>.stride * buffer.count))
        guard written > 0 else { return [] }
        return Array(buffer.prefix(Int(written))).filter { $0 > 0 }
    }

    private static func processName(_ pid: pid_t) -> String? {
        var buffer = [CChar](repeating: 0, count: Int(MAXPATHLEN))
        let length = proc_name(pid, &buffer, UInt32(buffer.count))
        guard length > 0 else { return nil }
        return String(cString: buffer)
    }

    private static func ownerUID(_ pid: pid_t) -> UInt32? {
        var info = proc_bsdinfo()
        let size = proc_pidinfo(pid, PROC_PIDTBSDINFO, 0, &info, Int32(MemoryLayout<proc_bsdinfo>.stride))
        guard size == Int32(MemoryLayout<proc_bsdinfo>.stride) else { return nil }
        return info.pbi_uid
    }

    private static func startTime(_ pid: pid_t) -> TimeInterval? {
        var info = proc_bsdinfo()
        let size = proc_pidinfo(pid, PROC_PIDTBSDINFO, 0, &info, Int32(MemoryLayout<proc_bsdinfo>.stride))
        guard size == Int32(MemoryLayout<proc_bsdinfo>.stride) else { return nil }
        return TimeInterval(info.pbi_start_tvsec) + TimeInterval(info.pbi_start_tvusec) / 1_000_000
    }

    private static func workingDirectory(_ pid: pid_t) -> String? {
        var info = proc_vnodepathinfo()
        let size = proc_pidinfo(pid, PROC_PIDVNODEPATHINFO, 0, &info, Int32(MemoryLayout<proc_vnodepathinfo>.stride))
        guard size == Int32(MemoryLayout<proc_vnodepathinfo>.stride) else { return nil }
        let path = withUnsafePointer(to: info.pvi_cdir.vip_path) { pointer in
            pointer.withMemoryRebound(to: CChar.self, capacity: Int(MAXPATHLEN)) { String(cString: $0) }
        }
        return path.isEmpty ? nil : path
    }

    private static func energyNanojoules(_ pid: pid_t) -> UInt64? {
        var info = rusage_info_v6()
        let result = withUnsafeMutablePointer(to: &info) { pointer in
            pointer.withMemoryRebound(to: rusage_info_t?.self, capacity: 1) { rebound in
                proc_pid_rusage(pid, RUSAGE_INFO_V6, rebound)
            }
        }
        guard result == 0 else { return nil }
        return info.ri_energy_nj
    }

    private static func listeningTCPPorts(_ pid: pid_t) -> [Int] {
        let bufferSize = proc_pidinfo(pid, PROC_PIDLISTFDS, 0, nil, 0)
        guard bufferSize > 0 else { return [] }
        let count = Int(bufferSize) / MemoryLayout<proc_fdinfo>.stride
        var fds = [proc_fdinfo](repeating: proc_fdinfo(), count: count)
        let written = proc_pidinfo(pid, PROC_PIDLISTFDS, 0, &fds, bufferSize)
        guard written > 0 else { return [] }
        var ports: [Int] = []
        for fd in fds.prefix(Int(written) / MemoryLayout<proc_fdinfo>.stride) where fd.proc_fdtype == PROX_FDTYPE_SOCKET {
            var info = socket_fdinfo()
            let size = proc_pidfdinfo(pid, fd.proc_fd, PROC_PIDFDSOCKETINFO, &info, Int32(MemoryLayout<socket_fdinfo>.stride))
            guard size == Int32(MemoryLayout<socket_fdinfo>.stride) else { continue }
            guard info.psi.soi_kind == SOCKINFO_TCP else { continue }
            let tcp = info.psi.soi_proto.pri_tcp
            guard tcp.tcpsi_state == TSI_S_LISTEN else { continue }
            let port = Int(UInt16(bigEndian: UInt16(tcp.tcpsi_ini.insi_lport)))
            if port > 0 { ports.append(port) }
        }
        return ports
    }
}
