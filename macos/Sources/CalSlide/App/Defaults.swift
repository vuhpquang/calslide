// App/Defaults.swift — where CalSlide keeps its settings. Debug builds use their own domain so a dev run
// never changes the installed copy's settings; snapshot runs use a throwaway one.
import Foundation

enum CalSlideDefaults {
    nonisolated(unsafe) static let store: UserDefaults = {
        if ProcessInfo.processInfo.environment["CALSLIDE_SNAPSHOT"] != nil {
            let name = "com.vuhpquang.calslide.snapshot"
            UserDefaults().removePersistentDomain(forName: name)
            return UserDefaults(suiteName: name)!
        }
        #if DEBUG
        return UserDefaults(suiteName: "com.vuhpquang.calslide.debug")!
        #else
        return .standard
        #endif
    }()
}
