import AppKit

struct Picture {
    let image: CGImage
    let scale: Int
    let size: CGSize
    let outside: Int
    let bytes: [UInt8]

    init?(_ url: URL) {
        guard let data = try? Data(contentsOf: url), let bitmap = NSBitmapImageRep(data: data), let image = bitmap.cgImage else { return nil }
        let width = image.width, height = image.height
        let scale = max(Int((CGFloat(width) / bitmap.size.width).rounded()), 1)
        var bytes = [UInt8](repeating: 0, count: width * height * 4)
        CGContext(data: &bytes, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
                  space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
            .draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
        let isSolid = (0..<(width * height)).map { bytes[$0 * 4 + 3] >= 250 }

        var distance = [Int32](repeating: 1 << 20, count: width * height)
        var left = width, right = -1, bottom = -1
        for y in 0..<height {
            for x in 0..<width where isSolid[y * width + x] && isSolid[y * width + width - 1 - x] {
                distance[y * width + x] = 0
                left = min(left, x)
                right = max(right, x)
                bottom = max(bottom, y)
            }
        }
        for y in 0..<height {
            for x in 0..<width {
                if x > 0 { distance[y * width + x] = min(distance[y * width + x], distance[y * width + x - 1] + 1) }
                if y > 0 { distance[y * width + x] = min(distance[y * width + x], distance[(y - 1) * width + x] + 1) }
            }
        }
        for y in (0..<height).reversed() {
            for x in (0..<width).reversed() {
                if x < width - 1 { distance[y * width + x] = min(distance[y * width + x], distance[y * width + x + 1] + 1) }
                if y < height - 1 { distance[y * width + x] = min(distance[y * width + x], distance[(y + 1) * width + x] + 1) }
            }
        }
        var outside = 0
        for y in scale..<height {
            for x in 0..<width where distance[y * width + x] > 3 && bytes[(y * width + x) * 4 + 3] > 5 { outside += 1 }
        }
        self.image = image
        self.scale = scale
        self.size = right < 0 ? .zero : CGSize(width: (right - left + 1) / scale, height: (bottom + 1) / scale)
        self.outside = outside
        self.bytes = bytes
    }

    func changes(from other: Picture) -> [Bool] {
        let pixels = bytes.count / 4
        guard bytes.count == other.bytes.count else { return [Bool](repeating: true, count: pixels) }
        return (0..<pixels).map { pixel in
            (0..<4).contains { abs(Int(bytes[pixel * 4 + $0]) - Int(other.bytes[pixel * 4 + $0])) > 24 }
        }
    }
}

struct Frame {
    let time: Int
    let picture: Picture
}

func inParallel<Value>(_ count: Int, _ make: (Int) -> Value) -> [Value] {
    var values = [Value?](repeating: nil, count: count)
    let lock = NSLock()
    DispatchQueue.concurrentPerform(iterations: count) { index in
        let value = make(index)
        lock.withLock { values[index] = value }
    }
    return values.map { $0! }
}

func develop(_ folder: URL) -> [Frame] {
    let names = ((try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? []).filter { $0.hasSuffix("ms.png") }.sorted()
    let frames = zip(names, inParallel(names.count) { Picture(folder.appendingPathComponent(names[$0])) }).compactMap { name, picture -> Frame? in
        guard let picture, let time = Int(name.dropLast(6).split(separator: "_").last ?? "") else { return nil }
        return Frame(time: time, picture: picture)
    }
    guard !frames.isEmpty else { fail("no frames in \(folder.path)") }
    return frames
}

func changedAnywhere(in frames: [Frame], since picture: Picture) -> [Bool] {
    inParallel(frames.count) { frames[$0].picture.changes(from: picture) }
        .reduce(into: [Bool](repeating: false, count: picture.bytes.count / 4)) { all, changes in
            for pixel in all.indices where changes[pixel] { all[pixel] = true }
        }
}

func fail(_ message: String) -> Never {
    FileHandle.standardError.write(Data((message + "\n").utf8))
    exit(2)
}

func points(_ size: CGSize) -> String { "\(Int(size.width))x\(Int(size.height))" }

func distance(_ a: CGSize, _ b: CGSize) -> CGFloat { max(abs(a.width - b.width), abs(a.height - b.height)) }

func drawSheet(_ film: [Frame], to url: URL) {
    let columns = 3, gap = 10
    let step = max(Double(film.count) / 18, 1)
    let frames = stride(from: 0, to: Double(film.count), by: step).prefix(18).map { film[Int($0)] }
    let width = frames[0].picture.image.width, height = frames[0].picture.image.height
    let rows = (frames.count + columns - 1) / columns
    let context = CGContext(data: nil, width: columns * (width + gap), height: rows * (height + gap), bitsPerComponent: 8, bytesPerRow: 0,
                            space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    context.setFillColor(CGColor(gray: 1, alpha: 1))
    context.fill(CGRect(x: 0, y: 0, width: context.width, height: context.height))
    NSGraphicsContext.current = NSGraphicsContext(cgContext: context, flipped: false)
    for (index, frame) in frames.enumerated() {
        let box = CGRect(x: (index % columns) * (width + gap), y: (rows - 1 - index / columns) * (height + gap), width: width, height: height)
        context.setFillColor(CGColor(srgbRed: 0.7, green: 0.76, blue: 0.84, alpha: 1))
        context.fill(box)
        context.draw(frame.picture.image, in: box)
        let leaks = frame.picture.outside > allowedOutside
        ("\(frame.time) ms" + (leaks ? "  \(frame.picture.outside) px outside" : "") as NSString)
            .draw(at: CGPoint(x: box.minX + 8, y: box.minY + 6),
                  withAttributes: [.font: NSFont.systemFont(ofSize: CGFloat(height) / 14, weight: .semibold), .foregroundColor: leaks ? NSColor.red : .black])
    }
    guard let png = NSBitmapImageRep(cgImage: context.makeImage()!).representation(using: .png, properties: [:]),
          (try? png.write(to: url)) != nil else { fail("cannot write \(url.path)") }
}

let allowedOutside = 40
let arguments = Array(CommandLine.arguments.dropFirst())
switch arguments.first {
case "shot" where arguments.count == 2:
    guard let picture = Picture(URL(fileURLWithPath: arguments[1])) else { fail("cannot read \(arguments[1])") }
    print("island=\(points(picture.size)) outside=\(picture.outside)px scale=\(picture.scale)x")
    if picture.size == .zero {
        print("EMPTY no island shows in this picture, so it proves nothing")
        exit(1)
    }
    print(picture.outside > allowedOutside ? "HALO  something shows around the island's solid shape, such as a shadow" : "CLEAN nothing shows outside the island's solid shape")
    exit(picture.outside > allowedOutside ? 1 : 0)

case "film" where arguments.count == 3:
    let frames = develop(URL(fileURLWithPath: arguments[1]))
    let before = frames.filter { $0.time < 0 }, after = frames.filter { $0.time >= 0 }
    guard let start = before.last?.picture else { fail("no frame in \(arguments[1]) shows the island before the command") }
    let limit = 130 * start.scale * start.scale
    let restless = changedAnywhere(in: before, since: start)
    func changesByCommand(since picture: Picture) -> [Bool] {
        inParallel(after.count) { index in
            zip(after[index].picture.changes(from: picture), restless).reduce(0) { $0 + ($1.0 && !$1.1 ? 1 : 0) } > limit
        }
    }
    guard let last = after.last, let first = changesByCommand(since: start).firstIndex(of: true) else {
        print("STILL the command changed nothing on the island, so this film proves nothing")
        exit(1)
    }
    print("frames=\(after.count) over=\(last.time)ms island=\(points(start.size))->\(points(last.picture.size)) scale=\(start.scale)x")
    let settled = changesByCommand(since: last.picture).lastIndex(of: true) ?? first
    drawSheet(Array(after[max(first - 1, 0)...min(max(first, settled) + 1, after.count - 1)]), to: URL(fileURLWithPath: arguments[2]))

    var problems: [String] = []
    let empty = after.filter { $0.picture.size == .zero }
    if let firstEmpty = empty.first {
        problems.append("EMPTY \(empty.count) of \(after.count) frames show no island, from \(firstEmpty.time) to \(empty.last!.time) ms")
    }
    let whole = distance(start.size, last.picture.size)
    let steps = zip([start.size] + after.map(\.picture.size), after).map { (from: $0, to: $1.picture.size, time: $1.time) }
    if whole > 20, let longest = steps.max(by: { distance($0.from, $0.to) < distance($1.from, $1.to) }), distance(longest.from, longest.to) > whole / 2 {
        problems.append("JUMP  the island went from \(points(longest.from)) to \(points(longest.to)) between two frames, at \(longest.time) ms, "
            + "so this film missed part of the animation")
    }
    let leaks = after.filter { $0.picture.outside > allowedOutside }
    if let worst = leaks.max(by: { $0.picture.outside < $1.picture.outside }) {
        problems.append("LEAK  \(leaks.count) of \(after.count) frames show something outside the island's solid shape, "
            + "from \(leaks[0].time) to \(leaks.last!.time) ms, worst \(worst.picture.outside)px at \(worst.time) ms")
    }
    print(problems.isEmpty ? "CLEAN no frame shows anything outside the island's solid shape" : problems.joined(separator: "\n"))
    exit(problems.isEmpty ? 0 : 1)

case "moves" where arguments.count == 4 && ["left", "right", "anywhere"].contains(arguments[3]):
    let frames = develop(URL(fileURLWithPath: arguments[1])), side = arguments[3]
    let first = frames[0].picture, width = first.image.width
    let place = side == "anywhere" ? "the island" : "the island's \(side) half"
    print("frames=\(frames.count) over=\(frames.last!.time - frames[0].time)ms island=\(points(first.size)) scale=\(first.scale)x")
    drawSheet(frames, to: URL(fileURLWithPath: arguments[2]))
    let moved = changedAnywhere(in: frames, since: first).enumerated().filter { pixel, changed in
        changed && (side == "anywhere" || (pixel % width < width / 2) == (side == "left"))
    }.map(\.offset)
    guard first.size != .zero, moved.count > 10 * first.scale * first.scale else {
        print("FROZEN nothing on \(place) moved")
        exit(1)
    }
    let columns = moved.map { $0 % width }, rows = moved.map { $0 / width }
    let area = CGSize(width: (columns.max()! - columns.min()! + 1) / first.scale, height: (rows.max()! - rows.min()! + 1) / first.scale)
    print("MOVES \(moved.count)px of \(place) changed, within \(points(area)) points")

default:
    fail("usage: pixels shot FILE | film FOLDER SHEET | moves FOLDER SHEET left|right|anywhere")
}
