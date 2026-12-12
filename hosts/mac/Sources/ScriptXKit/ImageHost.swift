import Foundation
import ImageIO
import UniformTypeIdentifiers
#if canImport(AppKit)
import AppKit
#endif
#if canImport(Photos)
import Photos
#endif

/// Bilder lesen und umwandeln (img.info, img.encode), Zwischenablage (sys.clipboard*) und Fotos (sys.photoSave).
enum ImageHost {
    /// Breite, Höhe (nach EXIF-Drehung) und Format eines Bildes.
    static func info(base64: String) throws -> [String: Any] {
        let (source, props) = try open(base64)
        var w = (props[kCGImagePropertyPixelWidth] as? NSNumber)?.intValue ?? 0
        var h = (props[kCGImagePropertyPixelHeight] as? NSNumber)?.intValue ?? 0
        if let o = (props[kCGImagePropertyOrientation] as? NSNumber)?.intValue, (5...8).contains(o) { swap(&w, &h) }
        return ["width": w, "height": h, "format": format(of: source)]
    }

    /// Wandelt nach PNG oder JPEG (EXIF-Drehung wird dabei angewendet).
    static func encode(base64: String, format: String, quality: Double) throws -> [String: Any] {
        let (source, props) = try open(base64)
        let w = (props[kCGImagePropertyPixelWidth] as? NSNumber)?.intValue ?? 0
        let h = (props[kCGImagePropertyPixelHeight] as? NSNumber)?.intValue ?? 0
        let opts: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: max(w, h, 1),
        ]
        guard let image = CGImageSourceCreateThumbnailAtIndex(source, 0, opts as CFDictionary)
                ?? CGImageSourceCreateImageAtIndex(source, 0, nil)
        else { throw WireError("invalid_params", "Bild nicht lesbar") }
        return ["data": try encode(image, format: format, quality: quality).base64EncodedString()]
    }

    static func encode(_ image: CGImage, format: String, quality: Double) throws -> Data {
        let type = format == "jpeg" ? UTType.jpeg : UTType.png
        let out = NSMutableData()
        guard let dest = CGImageDestinationCreateWithData(out, type.identifier as CFString, 1, nil) else {
            throw WireError("host_error", "Bild konnte nicht geschrieben werden")
        }
        CGImageDestinationAddImage(dest, image, [kCGImageDestinationLossyCompressionQuality: max(0, min(1, quality))] as CFDictionary)
        guard CGImageDestinationFinalize(dest) else { throw WireError("host_error", "Bild konnte nicht geschrieben werden") }
        return out as Data
    }

    private static func open(_ base64: String) throws -> (CGImageSource, [CFString: Any]) {
        guard let data = Data(base64Encoded: base64), !data.isEmpty,
              let source = CGImageSourceCreateWithData(data as CFData, nil), CGImageSourceGetCount(source) > 0,
              let props = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
              props[kCGImagePropertyPixelWidth] != nil
        else { throw WireError("invalid_params", "Kein lesbares Bild") }
        return (source, props)
    }

    private static func format(of source: CGImageSource) -> String {
        guard let id = CGImageSourceGetType(source) as String?, let type = UTType(id) else { return "unknown" }
        if type.conforms(to: .png) { return "png" }
        if type.conforms(to: .jpeg) { return "jpeg" }
        return type.preferredFilenameExtension ?? id
    }

    // MARK: Zwischenablage

    static func clipboardRead(_ p: [String: Any]) -> [String: Any] {
        #if canImport(AppKit)
        let pb = NSPasteboard.general
        if (p["type"] as? String) == "image" {
            if let png = pb.data(forType: .png) { return ["image": png.base64EncodedString()] }
            if let img = NSImage(pasteboard: pb), let tiff = img.tiffRepresentation,
               let rep = NSBitmapImageRep(data: tiff), let png = rep.representation(using: .png, properties: [:]) {
                return ["image": png.base64EncodedString()]
            }
            return ["image": NSNull()]
        }
        return ["text": pb.string(forType: .string) ?? NSNull()]
        #else
        return [:]
        #endif
    }

    static func clipboardWrite(_ p: [String: Any]) throws {
        #if canImport(AppKit)
        let pb = NSPasteboard.general
        if let b64 = p["image"] as? String {
            guard let png = Data(base64Encoded: b64) else { throw WireError("invalid_params", "Bild ist kein Base64") }
            pb.clearContents()
            pb.setData(png, forType: .png)
            if let img = NSImage(data: png), let tiff = img.tiffRepresentation { pb.setData(tiff, forType: .tiff) }
        } else {
            pb.clearContents()
            pb.setString((p["text"] as? String) ?? "", forType: .string)
        }
        #endif
    }

    // MARK: Fotos

    /// Fotos-Mediathek nur, wenn die App eine Begründung im Info.plist hat – sonst beendet macOS den Prozess beim Zugriff.
    static var canSavePhotos: Bool {
        Bundle.main.object(forInfoDictionaryKey: "NSPhotoLibraryAddUsageDescription") != nil
    }

    static func savePhoto(base64: String, done: @escaping @Sendable (Result<Any?, Error>) -> Void) {
        #if canImport(Photos)
        guard let data = Data(base64Encoded: base64) else { done(.failure(WireError("invalid_params", "Bild ist kein Base64"))); return }
        PHPhotoLibrary.requestAuthorization(for: .addOnly) { status in
            guard status == .authorized || status == .limited else {
                done(.failure(WireError("cancelled", "Kein Zugriff auf die Fotos-Mediathek (Systemeinstellungen › Datenschutz › Fotos)")))
                return
            }
            PHPhotoLibrary.shared().performChanges({
                PHAssetCreationRequest.forAsset().addResource(with: .photo, data: data, options: nil)
            }, completionHandler: { ok, error in
                done(ok ? .success(nil) : .failure(WireError("host_error", raw: error?.localizedDescription ?? String(localized: "Speichern fehlgeschlagen", bundle: .module))))
            })
        }
        #else
        done(.failure(WireError("unsupported", "sys.photoSave nicht unterstützt", feature: "sys.photoSave", platform: HostDispatcher.platform)))
        #endif
    }
}
