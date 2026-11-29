import Foundation

enum AppVersion {
    static var display: String {
        let info = Bundle.main.infoDictionary ?? [:]
        let marketingVersion = info["CFBundleShortVersionString"] as? String ?? "?"
        let flavor = info["FineTuneBuildFlavor"] as? String
        return flavor == "dev" ? "\(marketingVersion)-dev" : marketingVersion
    }
}
