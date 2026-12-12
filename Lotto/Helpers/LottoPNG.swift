import Foundation
import Vision
import ImageIO

nonisolated enum LottoPNG {
    static func scan(_ url: URL) throws -> (lines: [String], image: CGImage) {
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil),
              CGImageSourceGetType(source) as String? == "public.png",
              let image = CGImageSourceCreateThumbnailAtIndex(source, 0, [
                kCGImageSourceCreateThumbnailFromImageAlways: true,
                kCGImageSourceCreateThumbnailWithTransform: true,
                kCGImageSourceThumbnailMaxPixelSize: 3200
              ] as CFDictionary) else { throw CocoaError(.fileReadCorruptFile) }
        let w = image.width, h = image.height
        guard let ctx = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8,
                                  bytesPerRow: w, space: CGColorSpaceCreateDeviceGray(), bitmapInfo: 0),
              let pixels = ctx.data?.assumingMemoryBound(to: UInt8.self) else { throw CocoaError(.fileReadUnknown) }
        ctx.draw(image, in: CGRect(x: 0, y: 0, width: w, height: h))
        for i in 0..<(w*h) { pixels[i] = pixels[i] > 165 ? 0 : 255 }
        guard let mask = ctx.makeImage() else { throw CocoaError(.fileReadUnknown) }
        let request = VNRecognizeTextRequest()
        request.usesLanguageCorrection = false
        request.recognitionLanguages = ["en-US"]
        request.minimumTextHeight = 0.009
        try VNImageRequestHandler(cgImage: mask).perform([request])
        let observations = request.results ?? []
        guard let header = observations.first(where: {
            $0.topCandidates(1).first?.string.lowercased().contains("mine tall") == true
        }) else { throw CocoaError(.fileReadCorruptFile) }

        // Up to ten rows on a portrait ticket. Ignore the index column and purchase date.
        let scale = CGFloat(w) / CGFloat(h)
        var cells = Array(repeating: Array(repeating: "?", count: 7), count: 10)
        func read(_ results: [VNRecognizedTextObservation], band: CGRect = CGRect(x: 0, y: 0, width: w, height: h)) {
            for observation in results {
                let box = observation.boundingBox
                let midY = 1 - (band.minY + (1 - box.midY) * band.height) / CGFloat(h)
                let midX = (band.minX + box.midX * band.width) / CGFloat(w)
                guard let text = observation.topCandidates(1).first?.string else { continue }
                let parts = text.split(whereSeparator: { $0.isWhitespace })
                let x = (midX - 0.129) / 0.0916 - CGFloat(parts.count - 1) / 2
                let y = ((header.boundingBox.midY - midY) / scale - 0.086) / 0.1018
                let col = Int(x.rounded()), row = Int(y.rounded())
                guard (0..<10).contains(row), abs(x - CGFloat(col)) < 0.32, abs(y - CGFloat(row)) < 0.32,
                      abs(box.width * band.width / CGFloat(w) - CGFloat(parts.count - 1) * 0.0916) < 0.065 else { continue }
                for (offset, part) in parts.enumerated() {
                    let column = col + offset
                    guard (0..<7).contains(column), cells[row][column] == "?",
                          let number = Int(part), (1...34).contains(number) else { continue }
                    cells[row][column] = String(number)
                }
            }
        }
        read(observations)
        if cells.contains(where: { $0.contains("?") }) {
            try VNImageRequestHandler(cgImage: image).perform([request])
            read(request.results ?? [])
        }
        // Keep blank slots between detected rows so the row numbers stay aligned.
        guard let last = cells.lastIndex(where: { $0.filter { $0 != "?" }.count >= 2 }) else {
            throw CocoaError(.fileReadCorruptFile)
        }
        cells = Array(cells.prefix(last + 1))
        // Retry incomplete rows without the surrounding UI and row numbers.
        let width = CGFloat(w)
        for row in cells.indices where cells[row].contains("?") {
            let center = (1 - header.boundingBox.midY) * CGFloat(h) + (0.086 + CGFloat(row) * 0.1018) * width
            let band = CGRect(x: width * 0.088, y: center - width * 0.042,
                              width: width * 0.635, height: width * 0.084).integral
            guard let crop = mask.cropping(to: band) else { continue }
            try VNImageRequestHandler(cgImage: crop).perform([request])
            read(request.results ?? [], band: band)
            for col in cells[row].indices where cells[row][col] == "?" {
                let cell = CGRect(x: (0.089 + CGFloat(col) * 0.0916) * width,
                                  y: band.minY, width: 0.08 * width, height: band.height).integral
                guard let digit = mask.cropping(to: cell) else { continue }
                try VNImageRequestHandler(cgImage: digit).perform([request])
                read(request.results ?? [], band: cell)
            }
        }

        return (cells.map { $0.joined(separator: " ") }, image)
    }
}
