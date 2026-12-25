import Foundation

/// Dados da foto lidos dos metadados EXIF do JPEG (só leitura: o ficheiro nunca é alterado).
public struct PhotoInfo: Equatable, Sendable {
    public var camera: String?
    public var lens: String?
    public var aperture: Double?
    public var exposureTime: Double?
    public var iso: Int?
    public var focalLength: Double?
    public var exposureBias: Double?
    /// "AAAA:MM:DD HH:MM:SS", tal como a câmara grava.
    public var dateTaken: String?
    /// Dimensões reais da imagem (nil se o cabeçalho ainda não estiver nos dados lidos).
    public var pixelWidth: Int?
    public var pixelHeight: Int?

    public init(camera: String? = nil, lens: String? = nil, aperture: Double? = nil, exposureTime: Double? = nil,
                iso: Int? = nil, focalLength: Double? = nil, exposureBias: Double? = nil, dateTaken: String? = nil,
                pixelWidth: Int? = nil, pixelHeight: Int? = nil) {
        self.camera = camera
        self.lens = lens
        self.aperture = aperture
        self.exposureTime = exposureTime
        self.iso = iso
        self.focalLength = focalLength
        self.exposureBias = exposureBias
        self.dateTaken = dateTaken
        self.pixelWidth = pixelWidth
        self.pixelHeight = pixelHeight
    }

    // MARK: - Texto

    static func decimal(_ v: Double) -> String {
        let rounded = (v * 10).rounded() / 10
        let text = rounded == rounded.rounded() ? String(Int(rounded)) : String(rounded)
        return text.replacingOccurrences(of: ".", with: ",")
    }

    public var apertureText: String? { aperture.map { "f/" + Self.decimal($0) } }

    public var shutterText: String? {
        guard let t = exposureTime else { return nil }
        // Até 1/4 s mostra-se em fração, como no ecrã da câmara; daí para cima em segundos.
        return t <= 0.25 ? "1/\(Int((1 / t).rounded())) s" : Self.decimal(t) + " s"
    }

    public var isoText: String? { iso.map { "ISO \($0)" } }
    public var focalText: String? { focalLength.map { Self.decimal($0) + " mm" } }

    public var biasText: String? {
        exposureBias.map { abs($0) < 0.05 ? "0 EV" : ($0 > 0 ? "+" : "−") + Self.decimal(abs($0)) + " EV" }
    }

    /// "25/12/2026 14:03"
    public var dateText: String? {
        guard let parts = dateTaken?.split(separator: " "), parts.count == 2 else { return nil }
        let day = parts[0].split(separator: ":"), time = parts[1].split(separator: ":")
        guard day.count == 3, time.count >= 2 else { return nil }
        return "\(day[2])/\(day[1])/\(day[0]) \(time[0]):\(time[1])"
    }

    /// "f/2,8 · 1/250 s · ISO 400"
    public var exposureText: String? {
        let parts = [apertureText, shutterText, isoText].compactMap { $0 }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }

    public var isEmpty: Bool {
        camera == nil && lens == nil && aperture == nil && exposureTime == nil && iso == nil
            && focalLength == nil && dateTaken == nil
    }
}

/// Leitor mínimo de EXIF. Aceita ficheiros incompletos: basta o início do JPEG,
/// por isso não é preciso transferir a foto toda para mostrar os dados.
public enum ExifReader {
    /// Bytes suficientes para apanhar o bloco EXIF (no máximo 64 KB, logo no início).
    public static let headerLength = 128 * 1024

    public static func read(_ data: Data) -> PhotoInfo? {
        let bytes = [UInt8](data.prefix(1024 * 1024))
        guard bytes.count > 4, bytes[0] == 0xFF, bytes[1] == 0xD8 else { return nil }
        var info = PhotoInfo()
        var i = 2
        while i + 4 <= bytes.count {
            guard bytes[i] == 0xFF else { break }
            let marker = bytes[i + 1]
            if marker == 0xFF { i += 1; continue }
            if marker == 0xDA || marker == 0xD9 { break }
            let length = Int(bytes[i + 2]) << 8 | Int(bytes[i + 3])
            guard length >= 2 else { break }
            let start = i + 4
            let end = min(i + 2 + length, bytes.count)
            if marker == 0xE1, start + 6 <= end, Array(bytes[start..<start + 6]) == [0x45, 0x78, 0x69, 0x66, 0, 0] {
                TIFF(Array(bytes[(start + 6)..<end]))?.fill(&info)
            } else if (0xC0...0xCF).contains(marker), ![0xC4, 0xC8, 0xCC].contains(marker), start + 5 <= end {
                info.pixelHeight = Int(bytes[start + 1]) << 8 | Int(bytes[start + 2])
                info.pixelWidth = Int(bytes[start + 3]) << 8 | Int(bytes[start + 4])
                break
            }
            i += 2 + length
        }
        return info
    }

    private struct TIFF {
        let b: [UInt8]
        let little: Bool

        struct Entry {
            var type: Int
            var count: Int
            var offset: Int
        }

        init?(_ bytes: [UInt8]) {
            guard bytes.count >= 8 else { return nil }
            switch (bytes[0], bytes[1]) {
            case (0x49, 0x49): little = true
            case (0x4D, 0x4D): little = false
            default: return nil
            }
            b = bytes
        }

        func u16(_ o: Int) -> Int? {
            guard o >= 0, o + 2 <= b.count else { return nil }
            return little ? Int(b[o]) | Int(b[o + 1]) << 8 : Int(b[o]) << 8 | Int(b[o + 1])
        }

        func u32(_ o: Int) -> Int? {
            guard let a = u16(o), let c = u16(o + 2) else { return nil }
            return little ? a | c << 16 : a << 16 | c
        }

        func directory(at offset: Int) -> [Int: Entry] {
            guard let n = u16(offset) else { return [:] }
            var result: [Int: Entry] = [:]
            for k in 0..<n {
                let o = offset + 2 + k * 12
                guard let tag = u16(o), let type = u16(o + 2), let count = u32(o + 4) else { break }
                let sizes = [1: 1, 2: 1, 3: 2, 4: 4, 5: 8, 7: 1, 9: 4, 10: 8]
                guard let size = sizes[type], count > 0, count < 65536 else { continue }
                guard let value = size * count <= 4 ? o + 8 : u32(o + 8) else { break }
                result[tag] = Entry(type: type, count: count, offset: value)
            }
            return result
        }

        func string(_ e: Entry?) -> String? {
            guard let e, e.type == 2, e.offset + e.count <= b.count else { return nil }
            let raw = b[e.offset..<(e.offset + e.count)].prefix { $0 != 0 }
            let s = String(decoding: raw, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
            return s.isEmpty || s.allSatisfy({ $0 == "-" }) ? nil : s
        }

        func integer(_ e: Entry?) -> Int? {
            guard let e else { return nil }
            return e.type == 3 ? u16(e.offset) : e.type == 4 ? u32(e.offset) : nil
        }

        func rational(_ e: Entry?) -> Double? {
            guard let e, e.type == 5 || e.type == 10, let n = u32(e.offset), let d = u32(e.offset + 4), d != 0 else { return nil }
            if e.type == 10 {
                return Double(Int32(truncatingIfNeeded: n)) / Double(Int32(truncatingIfNeeded: d))
            }
            return Double(n) / Double(d)
        }

        func positive(_ v: Double?) -> Double? { v.flatMap { $0 > 0 ? $0 : nil } }

        func fill(_ info: inout PhotoInfo) {
            guard u16(2) == 42, let first = u32(4) else { return }
            let main = directory(at: first)
            info.camera = string(main[0x0110])
            info.dateTaken = string(main[0x0132])
            guard let pointer = integer(main[0x8769]) else { return }
            let exif = directory(at: pointer)
            info.exposureTime = positive(rational(exif[0x829A]))
            info.aperture = positive(rational(exif[0x829D]))
            info.iso = integer(exif[0x8827]).flatMap { $0 > 0 ? $0 : nil }
            info.dateTaken = string(exif[0x9003]) ?? info.dateTaken
            info.exposureBias = rational(exif[0x9204])
            info.focalLength = positive(rational(exif[0x920A]))
            info.lens = string(exif[0xA434])
        }
    }
}
