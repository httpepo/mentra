import Foundation

struct BluetoothAddress: Hashable {
    let hex: String

    init?(in text: String) {
        guard let match = text.firstMatch(of: Self.pattern) else { return nil }
        hex = text[match.range].filter(\.isHexDigit).lowercased()
    }

    private static let pattern = try! Regex("[0-9A-Fa-f]{2}(?:[-:][0-9A-Fa-f]{2}){5}")
}

enum HeadphoneModel: Equatable {
    case airPods, airPodsPro, airPodsMax, beats, headphones

    var symbolName: String {
        switch self {
        case .airPods: "airpods"
        case .airPodsPro: "airpods.pro"
        case .airPodsMax: "airpods.max"
        case .beats: "beats.headphones"
        case .headphones: "headphones"
        }
    }

    static let appleVendorID = 0x004C

    static let byProductID: [Int: HeadphoneModel] = [
        0x2002: .airPods, 0x200F: .airPods, 0x2013: .airPods, 0x2019: .airPods, 0x201B: .airPods,
        0x200E: .airPodsPro, 0x2014: .airPodsPro, 0x2024: .airPodsPro,
        0x200A: .airPodsMax, 0x201F: .airPodsMax,
        0x2003: .beats, 0x2005: .beats, 0x2006: .beats, 0x2009: .beats, 0x200B: .beats, 0x200C: .beats,
        0x200D: .beats, 0x2010: .beats, 0x2011: .beats, 0x2012: .beats, 0x2016: .beats, 0x2017: .beats,
    ]

    static let byName: [(fragment: String, model: HeadphoneModel)] = [
        ("airpods max", .airPodsMax), ("airpods pro", .airPodsPro), ("airpods", .airPods), ("beats", .beats),
    ]

    init(vendorID: Int?, productID: Int?, name: String) {
        if [nil, 0, Self.appleVendorID].contains(vendorID), let productID, let model = Self.byProductID[productID] {
            self = model
        } else {
            let lowered = name.lowercased()
            self = Self.byName.first { lowered.contains($0.fragment) }?.model ?? .headphones
        }
    }
}

enum HeadphoneBattery: Equatable {
    case unknown
    case buds(left: Int?, right: Int?, chargingCase: Int?)
    case single(Int)

    init(left: Int?, right: Int?, chargingCase: Int?, single: Int?) {
        let left = Self.level(left), right = Self.level(right), chargingCase = Self.level(chargingCase)
        if left != nil || right != nil || chargingCase != nil {
            self = .buds(left: left, right: right, chargingCase: chargingCase)
        } else if let single = Self.level(single) {
            self = .single(single)
        } else {
            self = .unknown
        }
    }

    var isKnown: Bool { self != .unknown }

    private static func level(_ raw: Int?) -> Int? {
        raw.flatMap { (1...100).contains($0) ? $0 : nil }
    }
}

struct AirPodsEvent: OverlayPayload {
    var name: String
    var model: HeadphoneModel
    var battery: HeadphoneBattery

    var symbolName: String { model.symbolName }
    var title: String { name }
    var meter: Double? { nil }

    static let sample = AirPodsEvent(name: "AirPods Pro", model: .airPodsPro,
                                     battery: .buds(left: 92, right: 88, chargingCase: 64))
}
