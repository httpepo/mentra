import CoreGraphics
import Darwin
import Foundation

func usage(of pid: Int32) -> rusage_info_v6? {
    var info = rusage_info_v6()
    let result = withUnsafeMutablePointer(to: &info) {
        $0.withMemoryRebound(to: rusage_info_t?.self, capacity: 1) { proc_pid_rusage(pid, RUSAGE_INFO_V6, $0) }
    }
    return result == 0 ? info : nil
}

func pointerMoves() -> UInt32 { CGEventSource.counterForEventType(.combinedSessionState, eventType: .mouseMoved) }

let arguments = CommandLine.arguments
guard arguments.count == 3, let pid = Int32(arguments[1]), let seconds = Double(arguments[2]), seconds >= 1, let start = usage(of: pid) else {
    FileHandle.standardError.write(Data("usage: cpu PID SECONDS, with a process of yours and at least one second\n".utf8))
    exit(2)
}
var timebase = mach_timebase_info_data_t()
mach_timebase_info(&timebase)
let clock = ContinuousClock.now, moves = pointerMoves()
usleep(UInt32(seconds * 1_000_000))
guard let end = usage(of: pid) else {
    FileHandle.standardError.write(Data("the process went away\n".utf8))
    exit(2)
}
let elapsed = (ContinuousClock.now - clock) / .seconds(1)
let ticks = Double(end.ri_user_time + end.ri_system_time) - Double(start.ri_user_time + start.ri_system_time)
let busy = ticks * Double(timebase.numer) / Double(timebase.denom) / 1e9 / elapsed * 100
let instructions = Double(end.ri_instructions - start.ri_instructions) / 1e6 / elapsed
let wakeups = Double(end.ri_pkg_idle_wkups + end.ri_interrupt_wkups - start.ri_pkg_idle_wkups - start.ri_interrupt_wkups) / elapsed
print(String(format: "cpu=%.2f%% instructions=%.0fM/s wakeups=%.0f/s pointer=%.0f/s over=%.0fs",
             busy, instructions, wakeups, Double(pointerMoves() &- moves) / elapsed, elapsed))
