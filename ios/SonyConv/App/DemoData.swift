import UIKit

/// Fotos de exemplo para o modo demonstração (recortes das capas do AlbumBG).
enum DemoData {
    /// Dados de exemplo, só para a demonstração.
    static func photoInfo(for item: CameraMedia) -> PhotoInfo {
        let day = (item.date ?? "").prefix(10).replacingOccurrences(of: "-", with: ":")
        return PhotoInfo(camera: "ILCE-6000", lens: "E 35mm F1.8 OSS", aperture: 2.8, exposureTime: 1.0 / 250,
                         iso: 400, focalLength: 35, exposureBias: 0.3, dateTaken: "\(day) 18:30:00")
    }

    static func makeMedia() -> [CameraMedia] {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("SonyConvDemo", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)

        let sources = ["demo_sala", "demo_boca"].compactMap { name -> UIImage? in
            guard let url = Bundle.main.url(forResource: name, withExtension: "jpg") else { return nil }
            return UIImage(contentsOfFile: url.path)
        }
        guard !sources.isEmpty else { return [] }

        // (fonte, centro x, centro y, zoom) de cada "foto"
        let crops: [(Int, CGFloat, CGFloat, CGFloat)] = [
            (0, 0.5, 0.45, 1.0), (1, 0.5, 0.5, 1.0), (0, 0.78, 0.42, 2.2), (1, 0.48, 0.62, 2.4),
            (0, 0.25, 0.7, 2.0), (1, 0.3, 0.3, 1.8), (0, 0.6, 0.2, 2.6), (1, 0.7, 0.75, 2.0),
            (0, 0.5, 0.85, 1.6), (1, 0.55, 0.4, 3.0), (0, 0.4, 0.5, 1.4), (1, 0.2, 0.55, 2.2),
            (0, 0.7, 0.62, 3.0), (1, 0.8, 0.2, 2.6), (0, 0.15, 0.3, 2.4),
        ]
        var result: [CameraMedia] = []
        for (i, crop) in crops.enumerated() {
            let source = sources[min(crop.0, sources.count - 1)]
            let name = String(format: "DSC%05d.JPG", 1240 - i)
            let file = dir.appendingPathComponent(name)
            if !FileManager.default.fileExists(atPath: file.path),
               let data = render(source, cx: crop.1, cy: crop.2, zoom: crop.3)?.jpegData(compressionQuality: 0.85) {
                try? data.write(to: file)
            }
            let size = (try? FileManager.default.attributesOfItem(atPath: file.path)[.size] as? NSNumber)?.int64Value
            let resource = DIDLResource(url: file, protocolInfo: "http-get:*:image/jpeg:DLNA.ORG_PN=JPEG_LRG;DLNA.ORG_CI=0",
                                        size: size ?? 0, width: 6000, height: 4000)
            let isVideo = i == 5
            result.append(CameraMedia(id: "demo-\(i)",
                                      filename: isVideo ? String(format: "MAH%05d.MP4", 31 - i) : name,
                                      kind: isVideo ? .video : .photo,
                                      date: String(format: "2026-12-%02dT1%d:00:00", 20 - i / 4, i % 10),
                                      original: resource,
                                      thumbnailURL: file,
                                      previewURL: isVideo ? nil : file))
        }
        return result
    }

    private static func render(_ image: UIImage, cx: CGFloat, cy: CGFloat, zoom: CGFloat) -> UIImage? {
        let side: CGFloat = 900
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        return UIGraphicsImageRenderer(size: CGSize(width: side, height: side), format: format).image { _ in
            let w = image.size.width, h = image.size.height
            let scale = max(side / w, side / h) * zoom
            let dw = w * scale, dh = h * scale
            let x = side / 2 - cx * dw
            let y = side / 2 - cy * dh
            image.draw(in: CGRect(x: min(0, max(side - dw, x)), y: min(0, max(side - dh, y)), width: dw, height: dh))
        }
    }
}
