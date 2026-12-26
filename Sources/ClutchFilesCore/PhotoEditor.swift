import CoreGraphics
import CoreImage
import Foundation

/// Slider values for the Edit tool. Defaults are "no change".
public struct PhotoAdjustments: Equatable, Sendable {
    public var exposure: Double = 0        // -2…2 EV
    public var brightness: Double = 0      // -0.5…0.5
    public var contrast: Double = 1        // 0.5…1.5
    public var saturation: Double = 1      // 0…2
    public var vibrance: Double = 0        // -1…1
    public var warmth: Double = 0          // -1…1 (cool…warm)
    public var highlights: Double = 1      // 0…1 (1 = unchanged)
    public var shadows: Double = 0         // -1…1
    public var dehaze: Double = 0          // 0…1
    public var clarity: Double = 0         // 0…1
    public var sharpness: Double = 0       // 0…2
    public var noiseReduction: Double = 0  // 0…1
    public var vignette: Double = 0        // 0…2
    public var grain: Double = 0           // 0…1

    public init() {}

    public var isIdentity: Bool { self == PhotoAdjustments() }
}

/// Applies PhotoAdjustments with Core Image.
public enum PhotoEditor {
    static let context = CIContext(options: [.workingColorSpace: CGColorSpace(name: CGColorSpace.sRGB)!])
    static let neutralTemperature: Double = 6500
    static let temperatureRange: Double = 2500

    public static func apply(_ adjustments: PhotoAdjustments, to input: CIImage) -> CIImage {
        guard !adjustments.isIdentity else { return input }
        let extent = input.extent
        var image = input

        if adjustments.exposure != 0 {
            image = image.applyingFilter("CIExposureAdjust", parameters: [kCIInputEVKey: adjustments.exposure])
        }
        if adjustments.highlights != 1 || adjustments.shadows != 0 {
            image = image.applyingFilter("CIHighlightShadowAdjust", parameters: [
                "inputHighlightAmount": adjustments.highlights, "inputShadowAmount": adjustments.shadows,
            ])
        }
        if adjustments.warmth != 0 {
            // Lowering the "from" temperature makes the image warmer.
            let from = neutralTemperature - adjustments.warmth * temperatureRange
            image = image.applyingFilter("CITemperatureAndTint", parameters: [
                "inputNeutral": CIVector(x: from, y: 0), "inputTargetNeutral": CIVector(x: neutralTemperature, y: 0),
            ])
        }
        let dehazeContrast = 1 + adjustments.dehaze * 0.25
        if adjustments.brightness != 0 || adjustments.contrast != 1 || adjustments.saturation != 1 || adjustments.dehaze != 0 {
            image = image.applyingFilter("CIColorControls", parameters: [
                kCIInputBrightnessKey: adjustments.brightness - adjustments.dehaze * 0.05,
                kCIInputContrastKey: adjustments.contrast * dehazeContrast,
                kCIInputSaturationKey: adjustments.saturation * (1 + adjustments.dehaze * 0.15),
            ])
        }
        if adjustments.vibrance != 0 {
            image = image.applyingFilter("CIVibrance", parameters: ["inputAmount": adjustments.vibrance])
        }
        if adjustments.noiseReduction > 0 {
            image = image.applyingFilter("CINoiseReduction", parameters: [
                "inputNoiseLevel": 0.02 * adjustments.noiseReduction, kCIInputSharpnessKey: 0.4,
            ])
        }
        if adjustments.clarity > 0 {
            image = image.applyingFilter("CIUnsharpMask", parameters: [
                kCIInputRadiusKey: max(extent.width, extent.height) * 0.01, kCIInputIntensityKey: adjustments.clarity * 0.8,
            ])
        }
        if adjustments.sharpness > 0 {
            image = image.applyingFilter("CISharpenLuminance", parameters: [kCIInputSharpnessKey: adjustments.sharpness])
        }
        if adjustments.vignette > 0 {
            image = image.applyingFilter("CIVignette", parameters: [
                kCIInputIntensityKey: adjustments.vignette, kCIInputRadiusKey: 1.5,
            ])
        }
        if adjustments.grain > 0 {
            image = addGrain(to: image, amount: adjustments.grain)
        }
        return image.cropped(to: extent)
    }

    public static func render(_ image: CGImage, with adjustments: PhotoAdjustments) throws -> CGImage {
        let output = apply(adjustments, to: CIImage(cgImage: image))
        guard let rendered = context.createCGImage(output, from: CGRect(x: 0, y: 0, width: image.width, height: image.height)) else {
            throw ImageEditError.renderFailed
        }
        return rendered
    }

    public static func save(_ url: URL, with adjustments: PhotoAdjustments) throws -> URL {
        let source = try SourceImage.load(url)
        let edited = try render(source.image, with: adjustments)
        return try ImageEncoder.save(edited, as: source.editedFormat, nextTo: url, suffix: "edited",
                                     properties: source.propertiesForEditedCopy)
    }


    private static func addGrain(to image: CIImage, amount: Double) -> CIImage {
        guard let noise = CIFilter(name: "CIRandomGenerator")?.outputImage else { return image }
        let alpha = 0.12 * amount
        let monochrome = noise
            .applyingFilter("CIColorMatrix", parameters: [
                "inputRVector": CIVector(x: 0, y: 1, z: 0, w: 0), "inputGVector": CIVector(x: 0, y: 1, z: 0, w: 0),
                "inputBVector": CIVector(x: 0, y: 1, z: 0, w: 0), "inputAVector": CIVector(x: 0, y: 0, z: 0, w: alpha),
                "inputBiasVector": CIVector(x: 0, y: 0, z: 0, w: 0),
            ])
            .cropped(to: image.extent)
        return monochrome.applyingFilter("CISoftLightBlendMode", parameters: [kCIInputBackgroundImageKey: image])
    }
}
