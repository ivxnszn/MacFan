import Darwin
import Foundation

/// Local process, port, and build sampling. Nothing leaves this Mac.
/// Energy is read with `proc_pid_rusage` v6 and only for processes owned by
/// the current user. Other processes stay listed as unmeasured.
enum CoderSampler {
    static func energySamples() -> [ProcessEnergySample] {
        var roots = ProjectRootCache()
        return pids().compactMap { pid in
            guard let info = processInfo(pid) else { return nil }
            // Another user's process exposes neither its energy nor its folder.
            let isOwn = info.uid == getuid()
            let energy = isOwn ? energyNanojoules(pid) : nil
            return ProcessEnergySample(
                pid: pid,
                name: info.name,
                startTime: info.startTime,
                energyNanojoules: energy,
                projectRoot: isOwn ? workingDirectory(pid).flatMap { roots.root(for: $0) } : nil,
                appName: executablePath(pid).flatMap(CoderDiagnostics.appName(forExecutable:)),
                measured: energy != nil
            )
        }
    }

    /// Local servers the owner started. A server bound to IPv4 and IPv6 is one
    /// entry, and macOS services are left out.
    static func listeningPorts() -> [ListeningPort] {
        var roots = ProjectRootCache()
        var ports: [ListeningPort] = []
        for pid in pids() {
            let listening = Set(listeningTCPPorts(pid))
            guard !listening.isEmpty,
                  let info = processInfo(pid),
                  let path = executablePath(pid), !CoderDiagnostics.isSystemExecutable(path) else { continue }
            let project = workingDirectory(pid).flatMap { roots.root(for: $0) }.map(CoderDiagnostics.projectName(forRoot:))
            ports += listening.map {
                ListeningPort(
                    port: $0,
                    pid: pid,
                    processName: info.name,
                    project: project,
                    startTime: info.startTime,
                    ownerUID: info.uid
                )
            }
        }
        return ports.sorted { ($0.port, $0.pid) < ($1.port, $1.pid) }
    }

    static func terminate(port: ListeningPort) -> Bool {
        guard let info = processInfo(port.pid) else { return false }
        guard CoderDiagnostics.canTerminate(
            ownerUID: info.uid,
            currentUID: getuid(),
            confirmedStart: port.startTime,
            observedStart: info.startTime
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

    /// Many processes share one working directory. Each folder is walked once
    /// per sample instead of once per process.
    private struct ProjectRootCache {
        private var known: [String: String?] = [:]
        private let home = FileManager.default.homeDirectoryForCurrentUser.path

        mutating func root(for directory: String) -> String? {
            if let cached = known[directory] { return cached }
            let root = CoderDiagnostics.gitRoot(
                startingAt: directory,
                hasGitMarker: { FileManager.default.fileExists(atPath: ($0 as NSString).appendingPathComponent(".git")) },
                parent: { current in
                    let parent = (current as NSString).deletingLastPathComponent
                    return parent == current ? nil : parent
                }
            )
            // Dotfiles kept in a repository at the home folder would otherwise
            // claim every process started from a plain terminal.
            let project = root == home ? nil : root
            known[directory] = .some(project)
            return project
        }
    }

    private static func pids() -> [pid_t] {
        let count = proc_listallpids(nil, 0)
        guard count > 0 else { return [] }
        var buffer = [pid_t](repeating: 0, count: Int(count))
        let written = proc_listallpids(&buffer, Int32(MemoryLayout<pid_t>.stride * buffer.count))
        guard written > 0 else { return [] }
        return Array(buffer.prefix(Int(written))).filter { $0 > 0 }
    }

    private struct ProcessInfoRecord {
        let name: String
        let uid: UInt32
        let startTime: TimeInterval
    }

    private static func processInfo(_ pid: pid_t) -> ProcessInfoRecord? {
        var info = proc_bsdinfo()
        let size = Int32(MemoryLayout<proc_bsdinfo>.stride)
        guard proc_pidinfo(pid, PROC_PIDTBSDINFO, 0, &info, size) == size else { return nil }
        var buffer = [CChar](repeating: 0, count: Int(MAXPATHLEN))
        guard proc_name(pid, &buffer, UInt32(buffer.count)) > 0 else { return nil }
        return ProcessInfoRecord(
            name: String(cString: buffer),
            uid: info.pbi_uid,
            startTime: TimeInterval(info.pbi_start_tvsec) + TimeInterval(info.pbi_start_tvusec) / 1_000_000
        )
    }

    private static func executablePath(_ pid: pid_t) -> String? {
        var buffer = [CChar](repeating: 0, count: 4 * Int(MAXPATHLEN))
        guard proc_pidpath(pid, &buffer, UInt32(buffer.count)) > 0 else { return nil }
        return String(cString: buffer)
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
            let port = Int(UInt16(bigEndian: UInt16(truncatingIfNeeded: tcp.tcpsi_ini.insi_lport)))
            if port > 0 { ports.append(port) }
        }
        return ports
    }
}
