import Foundation
import Photos

/// Grava ficheiros na app Fotos sem os recodificar.
///
/// `PHAssetCreationRequest.addResource(with:fileURL:options:)` guarda o ficheiro tal como está
/// (JPEG original com todos os metadados EXIF, resolução total, sem compressão adicional).
/// Não usamos `UIImage`/`UIImageWriteToSavedPhotosAlbum`, que recomprimiriam a imagem.
enum PhotoLibrarySaver {
    static func requestAccess() async -> Bool {
        let status = await PHPhotoLibrary.requestAuthorization(for: .addOnly)
        return status == .authorized || status == .limited
    }

    static func save(fileURL: URL, kind: MediaKind, filename: String) async throws {
        try await PHPhotoLibrary.shared().performChanges {
            let request = PHAssetCreationRequest.forAsset()
            let options = PHAssetResourceCreationOptions()
            options.originalFilename = filename
            options.shouldMoveFile = true
            request.addResource(with: kind == .photo ? .photo : .video, fileURL: fileURL, options: options)
        }
    }
}
