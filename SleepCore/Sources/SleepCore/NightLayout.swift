import Foundation

/// How much the night screen's construction site must shrink so the whole screen fits above the tab
/// bar (13e6 proposal). Pure arithmetic; the views measure the numbers.
public enum NightLayout {
    /// The default smallest scale – the morning's compact scale.
    public static let minSiteScale: Double = 0.6

    /// 14d (B49): the floor the night screen uses. Whenever its content would overflow (a battery / volume note in the setup, larger
    /// text) the site may shrink down to this scale so "Cancel night" stays above the tab bar. Measured on a 16 Pro at the default
    /// text size with both notes: English needs 0.38, Slovak and Czech 0.44, so 0.4 (the English overflow is about 6 pt, absorbed by
    /// the 16 pt margin above the tab bar). Below it the picture is too small to be worth it; the screen scrolls instead.
    public static let nightMinSiteScale: Double = 0.4

    /// 1 when the content fits; otherwise the scale that removes the overflow, clamped to `minScale…1`.
    /// - natural: the content's height with the site at scale 1 (without any slack a `Spacer` adds)
    /// - available: the room for the content above the tab bar
    /// - siteHeight: the site's natural (scale 1) height
    /// - minScale: the floor (default `minSiteScale`; 14d lets the night screen go lower rather than push "Cancel night" under the tab bar)
    public static func siteScale(natural: Double, available: Double, siteHeight: Double, minScale: Double = minSiteScale) -> Double {
        guard siteHeight > 0, natural > available else { return 1 }
        let scale = (available - (natural - siteHeight)) / siteHeight
        return min(1, max(minScale, scale))
    }
}
