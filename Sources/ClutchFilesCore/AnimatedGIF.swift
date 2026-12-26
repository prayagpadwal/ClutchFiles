import Foundation
import ImageIO

/// Animated GIF → MP4/WebM: same animation, typically ~10× smaller and playable everywhere.
public enum AnimatedGIF {
    public static func isAnimated(_ url: URL) -> Bool {
        guard url.pathExtension.lowercased() == "gif", let source = CGImageSourceCreateWithURL(url as CFURL, nil) else { return false }
        return CGImageSourceGetCount(source) > 1
    }

    public static let videoTargets: [MediaFormat] = [.mp4, .webm]

    public static func convert(_ url: URL, to format: MediaFormat, cancellation: CancellationToken? = nil,
                               progress: ((Double) -> Void)? = nil) throws -> URL {
        precondition(videoTargets.contains(format), "GIFs convert to MP4 or WebM")
        let bytes = (try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0
        if let violation = ProcessingLimits.violation(kind: .video, bytes: bytes, duration: 0, operation: .convert(format)) { throw violation }
        let info = try MediaProbe.info(for: url)
        if let violation = ProcessingLimits.violation(kind: .video, bytes: bytes, duration: info.duration, operation: .convert(format)) {
            throw violation
        }
        let output = OutputNamer.destination(for: url, fileExtension: format.fileExtension)
        // H.264/VP9 need even dimensions and 4:2:0 colour; GIFs often have odd sizes.
        var arguments = ["-hide_banner", "-nostdin", "-n", "-loglevel", "error", "-progress", "pipe:1", "-nostats",
                         "-i", url.path, "-an", "-vf", "pad=ceil(iw/2)*2:ceil(ih/2)*2", "-pix_fmt", "yuv420p"]
        arguments += format == .mp4
            ? ["-c:v", "h264_videotoolbox", "-q:v", "65", "-tag:v", "avc1", "-movflags", "+faststart"]
            : ["-c:v", "libvpx-vp9", "-crf", "32", "-b:v", "0", "-row-mt", "1"]
        try FFmpegRunner.run(arguments + [output.path], output: output, duration: info.duration,
                             cancellation: cancellation, progress: progress)
        return output
    }
}
