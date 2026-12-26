import Foundation
import Vision

/// Finds photos that look the same without being byte-for-byte identical:
/// burst shots, edits, resized or re-saved copies, HEIC/JPEG pairs. Uses
/// Vision feature prints, on this Mac. Cloud-only photos are skipped so
/// nothing downloads.
public enum SimilarPhotos {
    /// Feature-print distance under which two photos count as look-alikes.
    /// Kept strict on purpose. In testing, re-saved, brightened
    /// or slightly cropped copies mostly 0.02–0.3; the closest two different
    /// photos scored 0.36. Heavily shrunk copies can score far higher and are missed,
    /// which is better than calling two different photos the same.
    public static let maxDistance: Float = 0.3
    /// Comparing every pair grows with the square of the count.
    public static let maxPhotos = 3_000
    /// Very large images are slow to read and rarely look-alike photos.
    private static let maxPhotoBytes: Int64 = 60_000_000

    /// Look-alike groups, largest file first in each (it has the most detail).
    /// Photos that are exact copies are already in `exact`; only the kept one
    /// of each exact group is compared here.
    public static func groups<Print>(
        in items: [FileItem], excluding exact: [DuplicateGroup],
        print: (URL) -> Print?, distance: (Print, Print) -> Float?
    ) -> [DuplicateGroup] {
        let exactExtras = Set(exact.flatMap(\.extras).map(\.url))
        let photos = items
            .filter { $0.category == .images && $0.bytes <= maxPhotoBytes && !exactExtras.contains($0.url) }
            .prefix(maxPhotos)
            .compactMap { item in print(item.url).map { (item, $0) } }

        var parent = Array(photos.indices)
        func root(_ i: Int) -> Int {
            var i = i
            while parent[i] != i { parent[i] = parent[parent[i]]; i = parent[i] }
            return i
        }
        for i in photos.indices {
            for j in photos.indices where j > i {
                if let d = distance(photos[i].1, photos[j].1), d < maxDistance { parent[root(j)] = root(i) }
            }
        }

        return Dictionary(grouping: photos.indices, by: root).values
            .filter { $0.count > 1 }
            .map { members in
                let files = members.map { photos[$0].0 }.sorted { a, b in
                    a.bytes != b.bytes ? a.bytes > b.bytes : DuplicateFinder.keepFirst(a, b)
                }
                return DuplicateGroup(id: "similar:" + files[0].url.path, files: files)
            }
            .sorted { ($0.reclaimableBytes, $1.keeper.name) > ($1.reclaimableBytes, $0.keeper.name) }
    }

    /// Groups real photos with Vision.
    public static func groups(in items: [FileItem], excluding exact: [DuplicateGroup]) -> [DuplicateGroup] {
        groups(in: items, excluding: exact, print: featurePrint(of:), distance: distance)
    }

    public static func featurePrint(of url: URL) -> VNFeaturePrintObservation? {
        guard !DuplicateFinder.isCloudOnly(url) else { return nil }
        let request = VNGenerateImageFeaturePrintRequest()
        do {
            try VNImageRequestHandler(url: url).perform([request])
        } catch {
            return nil
        }
        return request.results?.first
    }

    public static func distance(_ a: VNFeaturePrintObservation, _ b: VNFeaturePrintObservation) -> Float? {
        var result: Float = 0
        return (try? a.computeDistance(&result, to: b)) != nil ? result : nil
    }
}
