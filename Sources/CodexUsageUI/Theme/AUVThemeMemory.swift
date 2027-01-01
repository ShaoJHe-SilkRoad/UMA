import Foundation

/// What is kept only to be quick goes when a window is closed. What is still
/// on the screen has its own hold on its pictures, and stays.
@MainActor
public enum AUVThemeMemory {
    /// At launch: pictures once worked out are kept on the disk, and in
    /// memory only while they are on the screen.
    public static func start(cache root: URL? = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first) {
        AUVThemeStash.open(in: root?.appendingPathComponent(Bundle.main.bundleIdentifier ?? "com.silkrd.uma", isDirectory: true))
        AUVThemeRest.also = [{ AUVThemePortraits.letGo(unused: $0); AUVThemePictures.letGo(unused: $0) }]
    }

    public static func tidy() {
        AUVPosterThumbs.forget()
        AUVThemeRest.now()
    }

    public static var census: String { AUVThemePictures.census + ", posters \(AUVPosterStore.bytes / 1_048_576) MB" }

    /// Pages that hold nothing any more go back to the system.
    public static func giveBack() { malloc_zone_pressure_relief(nil, 0) }

    private static var soon: Task<Void, Never>?
    /// The same, once things are quiet: reading every agent leaves a good
    /// deal behind that is empty at once. Off the main thread.
    public static func giveBackSoon(after wait: Duration = .seconds(3)) {
        soon?.cancel()
        soon = Task.detached(priority: .utility) {
            try? await Task.sleep(for: wait)
            if !Task.isCancelled { malloc_zone_pressure_relief(nil, 0) }
        }
    }

    /// What the system counts for this app, in megabytes.
    public static var megabytes: Int {
        var info = task_vm_info_data_t(), size = mach_msg_type_number_t(MemoryLayout<task_vm_info_data_t>.size / MemoryLayout<natural_t>.size)
        let result = withUnsafeMutablePointer(to: &info) { $0.withMemoryRebound(to: integer_t.self, capacity: Int(size)) { task_info(mach_task_self_, task_flavor_t(TASK_VM_INFO), $0, &size) } }
        return result == KERN_SUCCESS ? Int(info.phys_footprint / 1_048_576) : 0
    }
}
