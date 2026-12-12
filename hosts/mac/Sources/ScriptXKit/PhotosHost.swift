import Foundation
import Photos

/// sys.photosLatest und sys.photosRemove – die neuesten Bilder der Fotos-Mediathek.
enum PhotosHost {
    typealias Done = @Sendable (Result<Any?, Error>) -> Void

    static func call(_ name: String, kind: String, count: Int, done: @escaping Done) {
        PHPhotoLibrary.requestAuthorization(for: .readWrite) { status in
            guard status == .authorized || status == .limited else { done(.failure(MacSystemServices.denied("deine Fotos", "Fotos"))); return }
            // Antwort kommt auf einer Hintergrund-Queue; das Laden blockiert, darum sicherheitshalber auf eine eigene.
            DispatchQueue.global(qos: .userInitiated).async {
                let found = assets(kind, count)
                if name == "sys.photosRemove" { remove(found, done) } else { done(.success(["images": found.compactMap(jpeg)])) }
            }
        }
    }

    private static func assets(_ kind: String, _ count: Int) -> [PHAsset] {
        let o = PHFetchOptions()
        o.sortDescriptors = [NSSortDescriptor(key: "creationDate", ascending: false)]
        o.fetchLimit = max(1, count)
        o.predicate = kind == "screenshot"
            ? NSPredicate(format: "mediaType = %d AND (mediaSubtypes & %d) != 0", PHAssetMediaType.image.rawValue, PHAssetMediaSubtype.photoScreenshot.rawValue)
            : NSPredicate(format: "mediaType = %d", PHAssetMediaType.image.rawValue)
        let r = PHAsset.fetchAssets(with: o)
        return (0..<r.count).map { r.object(at: $0) }
    }

    /// Als JPEG (Originale sind oft HEIC); bei Bedarf aus iCloud geladen.
    private static func jpeg(_ asset: PHAsset) -> String? {
        let o = PHImageRequestOptions()
        o.isSynchronous = true
        o.isNetworkAccessAllowed = true
        o.deliveryMode = .highQualityFormat
        var data: Data?
        PHImageManager.default().requestImageDataAndOrientation(for: asset, options: o) { d, _, _, _ in data = d }
        guard let data else { return nil }
        return (try? ImageHost.encode(base64: data.base64EncodedString(), format: "jpeg", quality: 0.95))?["data"] as? String
    }

    /// macOS fragt vor dem Löschen selbst nach.
    private static func remove(_ list: [PHAsset], _ done: @escaping Done) {
        guard !list.isEmpty else { done(.failure(WireError("not_found", "Kein Bild in der Fotos-Mediathek."))); return }
        let box = UncheckedBox(value: list)
        PHPhotoLibrary.shared().performChanges({ PHAssetChangeRequest.deleteAssets(box.value as NSArray) }, completionHandler: { ok, error in
            done(ok ? .success(nil) : .failure(WireError("cancelled", raw: error?.localizedDescription ?? String(localized: "Nicht gelöscht", bundle: .module))))
        })
    }
}
