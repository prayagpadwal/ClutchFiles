import Foundation

public enum ImageEditError: Error, Equatable, LocalizedError {
    case unreadableSource
    case emptySelection
    case renderFailed
    case encodeFailed(ImageFormat)
    case writeFailed

    public var errorDescription: String? {
        switch self {
        case .unreadableSource: return "The file couldn't be read as an image."
        case .emptySelection: return "The selected area is empty."
        case .renderFailed: return "The image couldn't be processed."
        case .encodeFailed(let format): return "The image couldn't be saved as \(format.label)."
        case .writeFailed: return "Writing the new file failed."
        }
    }
}
