// Raw values are the Metal mode IDs and match the menu and number keys.
enum Visualization: Int, CaseIterable {
    case orbit = 0
    case kaleidoscope = 1
    case liquid = 2
    case livingCover = 3
    case jewelCase = 4
    case infiniteZoom = 5
    case director = 6
    case slowBurn = 7
    case kidA = 8
    case livingWorlds = 9
    case spinningCD = 10

    var menuTitle: String {
        switch self {
        case .orbit: return "1   Orbit"
        case .kaleidoscope: return "2   Kaleidoscope"
        case .liquid: return "3   Liquid"
        case .livingCover: return "4   Living cover"
        case .jewelCase: return "5   Jewel Case"
        case .infiniteZoom: return "6   Infinite zoom"
        case .director: return "7   Director"
        case .slowBurn: return "8   Slow burn"
        case .kidA: return "9   Kid A"
        case .livingWorlds: return "0   Living Worlds"
        case .spinningCD: return "S   Spinning CD"
        }
    }
}
