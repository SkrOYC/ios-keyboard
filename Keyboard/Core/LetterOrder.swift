import Foundation

enum LetterOrder: String, CaseIterable, Equatable {
    case familiar
    case thumbSplit
    case keepEA

    var letters: String {
        switch self {
        case .familiar: return "wqzeasxtrdcgfnvyuhmiljbopk"
        case .thumbSplit: return "wqztnsxlrdcgfmvyuhaiejbopk"
        case .keepEA: return "wqzueaxyoijgtcvfrhmdnsbkpl"
        }
    }

    var title: String {
        switch self {
        case .familiar: return "Familiar"
        case .thumbSplit: return "Thumb-split"
        case .keepEA: return "Keep e·a"
        }
    }

    private static let familiarLetters = "wqzeasxtrdcgfnvyuhmiljbopk".map(String.init)
    private static let thumbSplitLetters = "wqztnsxlrdcgfmvyuhaiejbopk".map(String.init)
    private static let keepEALetters = "wqzueaxyoijgtcvfrhmdnsbkpl".map(String.init)

    private var letterValues: [String] {
        switch self {
        case .familiar: return Self.familiarLetters
        case .thumbSplit: return Self.thumbSplitLetters
        case .keepEA: return Self.keepEALetters
        }
    }

    func letter(at index: Int) -> String { letterValues[index] }
}

enum SymbolLayer {
    static let symbols = "()\"'-:;147*2580369#$%+=@&/"
    private static let symbolValues = symbols.map(String.init)
    static func symbol(at index: Int) -> String { symbolValues[index] }
}

enum KeyboardLayer: Equatable { case letters, symbols }

func keyLabel(_ key: HexKey, layer: KeyboardLayer, order: LetterOrder, capsLock: Bool = false) -> String {
    if key.isLayer { return layer == .letters ? "123" : "abc" }
    if key.isPeriod { return "." }
    guard let index = key.letterIndex else { return "" }
    if layer == .symbols { return SymbolLayer.symbol(at: index) }
    let letter = order.letter(at: index)
    return capsLock ? letter.uppercased() : letter
}
