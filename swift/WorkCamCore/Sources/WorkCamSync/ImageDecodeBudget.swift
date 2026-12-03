// FM-03 E07: the decode-memory budget model. The app layer feeds
// CGImageSource with kCGImageSourceThumbnailMaxPixelSize; this
// component decides that number from the DISPLAY TARGET and the
// memory budget - so a 48MP source never becomes a 192MB bitmap for
// a 300pt cell.
//
// Contract (the tests pin every line):
//  - never upscale: a source smaller than the target decodes native
//  - area-matched downsample: the decode covers the target with the
//    source's aspect ratio intact, ~target-pixels of data, not more
//  - the estimate is width*height*4 (RGBA8); the caller compares it
//    against the budget and decides the degradation
//  - a decode that busts the budget even after capping is NAMED
//    (exceedsBudget) - never silently attempted

public struct ImageDecodeBudget: Sendable, Equatable {

    public struct Decision: Sendable, Equatable {
        /// Feed kCGImageSourceThumbnailMaxPixelSize (the LONG side).
        public let maxPixelSize: Int
        /// The pixels the decode will build: w*h*4 (RGBA8).
        public let estimatedBytes: Int
        /// true = the source exceeded the target; the decode
        /// downsamples to fit it.
        public let capped: Bool
        /// true = even the CAPPED decode busts budgetBytes - the
        /// caller must degrade (smaller target, placeholder, or an
        /// honest failure), never just try it.
        public let exceedsBudget: Bool
    }

    /// Per-decode memory budget (bytes). The 32MiB default fits the
    /// derivative pipeline's worst case (a 4K-ish RGBA surface).
    public let budgetBytes: Int

    public init(budgetBytes: Int = 32 * 1024 * 1024) {
        precondition(budgetBytes > 0, "budget must be positive")
        self.budgetBytes = budgetBytes
    }

    /// sourceWidth/Height: the ORIGINAL's pixel dimensions.
    /// targetWidth/Height: the display target in PIXELS
    /// (points * screen scale) - what the user actually sees.
    public func decide(sourceWidth: Int, sourceHeight: Int,
                       targetWidth: Int, targetHeight: Int) -> Decision {
        precondition(sourceWidth > 0 && sourceHeight > 0,
                      "source must have positive dimensions")
        precondition(targetWidth > 0 && targetHeight > 0,
                      "target must have positive dimensions")
        let sourcePixels = Double(sourceWidth) * Double(sourceHeight)
        let targetPixels = Double(targetWidth) * Double(targetHeight)
        if sourcePixels <= targetPixels {
            // never upscale: decode native
            let bytes = sourceWidth * sourceHeight * 4
            return Decision(maxPixelSize: max(sourceWidth, sourceHeight),
                            estimatedBytes: bytes,
                            capped: false,
                            exceedsBudget: bytes > budgetBytes)
        }
        // area-matched downsample, aspect preserved
        let scale = (targetPixels / sourcePixels).squareRoot()
        let decodeW = (Double(sourceWidth) * scale).rounded(.up)
        let decodeH = (Double(sourceHeight) * scale).rounded(.up)
        let longSide = Int(max(decodeW, decodeH))
        let bytes = Int(decodeW * decodeH) * 4
        return Decision(maxPixelSize: longSide,
                        estimatedBytes: bytes,
                        capped: true,
                        exceedsBudget: bytes > budgetBytes)
    }
}
