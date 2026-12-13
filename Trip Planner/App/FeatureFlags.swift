import Foundation

/// Launch switches that stay in the app so a later release can turn a surface back on.
enum FeatureFlags {
    /// Root Explore tab, and the sign-in slide that promotes it.
    ///
    /// Off for the v2 launch. Set this to `true` to show Explore again.
    static let exploreTabEnabled = false
}
