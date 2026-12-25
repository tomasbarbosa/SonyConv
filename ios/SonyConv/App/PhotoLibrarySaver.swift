import Foundation
import Photos

/// Grava ficheiros na app Fotos sem os recodificar, dentro do álbum "A6000".
///
/// `PHAssetCreationRequest.addResource(with:fileURL:options:)` guarda o ficheiro tal como está
/// (JPEG original com todos os metadados EXIF, resolução total, sem compressão adicional).
/// Não usamos `UIImage`/`UIImageWriteToSavedPhotosAlbum`, que recomprimiriam a imagem.
enum PhotoLibrarySaver {
    static let albumName = "A6000"

    enum Access {
        /// Acesso total: o iOS só deixa criar e usar álbuns assim.
        case full
        /// Só pode acrescentar fotos à Galeria, sem álbum.
        case addOnly
        case denied
    }

    static func requestAccess() async -> Access {
        switch await PHPhotoLibrary.requestAuthorization(for: .readWrite) {
        case .authorized:
            return .full
        case .limited:
            return .addOnly
        default:
            let status = await PHPhotoLibrary.requestAuthorization(for: .addOnly)
            return status == .authorized || status == .limited ? .addOnly : .denied
        }
    }

    /// Guarda o ficheiro. Devolve true se ficou no álbum "A6000", false se ficou só na Galeria.
    @discardableResult
    static func save(fileURL: URL, kind: MediaKind, filename: String, access: Access) async throws -> Bool {
        // Se o álbum falhar, a foto é guardada na mesma.
        let album = access == .full ? try? await findOrCreateAlbum() : nil
        try await PHPhotoLibrary.shared().performChanges {
            let request = PHAssetCreationRequest.forAsset()
            let options = PHAssetResourceCreationOptions()
            options.originalFilename = filename
            options.shouldMoveFile = true
            request.addResource(with: kind == .photo ? .photo : .video, fileURL: fileURL, options: options)
            if let album, let asset = request.placeholderForCreatedAsset {
                PHAssetCollectionChangeRequest(for: album)?.addAssets([asset] as NSArray)
            }
        }
        return album != nil
    }

    private static func findAlbum() -> PHAssetCollection? {
        let options = PHFetchOptions()
        options.predicate = NSPredicate(format: "localizedTitle = %@", albumName)
        return PHAssetCollection.fetchAssetCollections(with: .album, subtype: .albumRegular, options: options).firstObject
    }

    private static func findOrCreateAlbum() async throws -> PHAssetCollection? {
        if let album = findAlbum() { return album }
        try await PHPhotoLibrary.shared().performChanges {
            PHAssetCollectionChangeRequest.creationRequestForAssetCollection(withTitle: albumName)
        }
        return findAlbum()
    }
}
