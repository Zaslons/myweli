// Reads the text of images with the system's text recognition (Vision) and
// prints it as JSON: for each file, its size and every line read, with the
// line's box as a share of the image (origin at the BOTTOM left, as Vision
// gives it) and Vision's confidence.
//
//   readtext a.png b.png …
//
// check_frames.py compiles and runs this, and judges what it read. Nothing
// is judged here. Language correction is off: a corrected word is a word the
// image did not show.
import Foundation
import ImageIO
import Vision

func fail(_ message: String, _ code: Int32) -> Never {
    FileHandle.standardError.write((message + "\n").data(using: .utf8)!)
    exit(code)
}

@main
struct ReadText {
    static func main() {
        let paths = Array(CommandLine.arguments.dropFirst())
        if paths.isEmpty { fail("usage: readtext <image> …", 64) }
        var out: [[String: Any]] = []
        for path in paths {
            guard let source = CGImageSourceCreateWithURL(URL(fileURLWithPath: path) as CFURL, nil),
                  let image = CGImageSourceCreateImageAtIndex(source, 0, nil)
            else { fail("cannot open \(path)", 2) }
            let request = VNRecognizeTextRequest()
            request.recognitionLevel = .accurate
            request.recognitionLanguages = ["fr-FR", "en-US"]
            request.usesLanguageCorrection = false
            do {
                try VNImageRequestHandler(cgImage: image, options: [:]).perform([request])
            } catch {
                fail("text recognition failed on \(path): \(error)", 3)
            }
            guard let observations = request.results else {
                fail("text recognition gave no result for \(path)", 3)
            }
            var lines: [[String: Any]] = []
            for observation in observations {
                guard let best = observation.topCandidates(1).first else { continue }
                let box = observation.boundingBox
                lines.append([
                    "text": best.string,
                    "confidence": best.confidence,
                    "box": [box.origin.x, box.origin.y, box.size.width, box.size.height],
                ])
            }
            out.append(["file": path, "width": image.width, "height": image.height, "lines": lines])
        }
        guard let data = try? JSONSerialization.data(withJSONObject: out, options: [.sortedKeys]) else {
            fail("cannot write the result", 4)
        }
        FileHandle.standardOutput.write(data)
    }
}
