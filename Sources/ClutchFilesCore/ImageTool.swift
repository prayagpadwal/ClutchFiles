import Foundation

/// The Command-wheel tools.
public enum ImageTool: String, CaseIterable, Sendable {
    case compress, formPhoto, metadata, edit, annotate, background, crop, redact

    public var title: String {
        switch self {
        case .compress: return "Compress"
        case .formPhoto: return "Form Photo"
        case .metadata: return "Metadata"
        case .edit: return "Edit"
        case .annotate: return "Annotate"
        case .background: return "Background"
        case .crop: return "Crop"
        case .redact: return "Redact"
        }
    }

    public var windowTitle: String {
        switch self {
        case .compress: return "Compress Images"
        case .formPhoto: return "Photo for a Form"
        case .metadata: return "Edit Metadata"
        case .edit: return "Edit Photo"
        case .annotate: return "Annotate Photo"
        case .background: return "Background"
        case .crop: return "Crop Images"
        case .redact: return "Redact Photo"
        }
    }

    /// SF Symbol shown on the wheel slice.
    public var symbolName: String {
        switch self {
        case .compress: return "arrow.down.right.and.arrow.up.left"
        case .formPhoto: return "person.crop.square"
        case .metadata: return "tag"
        case .edit: return "slider.horizontal.3"
        case .annotate: return "pencil.and.outline"
        case .background: return "photo.on.rectangle"
        case .crop: return "crop"
        case .redact: return "eye.slash"
        }
    }

    /// Tools that apply the same settings to every file in a multi-file drop.
    public var supportsBatch: Bool {
        switch self {
        case .compress, .metadata, .crop: return true
        case .formPhoto, .edit, .annotate, .background, .redact: return false
        }
    }
}

/// Decides which tools the Command wheel offers for a dragged selection.
public enum ToolRouter {
    public static func tools(for urls: [URL]) -> [ImageTool] {
        guard !urls.isEmpty, urls.allSatisfy({ ImageFormat(detecting: $0)?.isReadable == true }) else { return [] }
        return urls.count == 1 ? ImageTool.allCases : ImageTool.allCases.filter(\.supportsBatch)
    }
}
