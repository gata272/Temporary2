import SwiftUI

// MARK: - 原形化

enum Lemmatizer {
    static let irregular: [String: String] = [
        "am": "be", "is": "be", "are": "be", "was": "be", "were": "be",
        "been": "be", "being": "be", "has": "have", "had": "have",
        "does": "do", "did": "do", "done": "do", "went": "go", "gone": "go",
        "saw": "see", "seen": "see", "took": "take", "taken": "take",
        "gave": "give", "given": "give", "found": "find", "thought": "think",
        "told": "tell", "became": "become", "left": "leave", "felt": "feel",
        "brought": "bring", "began": "begin", "begun": "begin", "kept": "keep",
        "held": "hold", "wrote": "write", "written": "write", "stood": "stand",
        "heard": "hear", "let": "let", "meant": "mean", "set": "set",
        "met": "meet", "ran": "run", "paid": "pay", "sat": "sit",
        "spoke": "speak", "spoken": "speak", "lay": "lie", "led": "lead",
        "read": "read", "grew": "grow", "grown": "grow", "lost": "lose",
        "fell": "fall", "fallen": "fall", "sent": "send", "built": "build",
        "understood": "understand", "drew": "draw", "drawn": "draw",
        "broke": "break", "broken": "break", "spent": "spend", "cut": "cut",
        "rose": "rise", "risen": "rise", "drove": "drive", "driven": "drive",
        "bought": "buy", "wore": "wear", "worn": "wear", "chose": "choose",
        "chosen": "choose", "sought": "seek", "threw": "throw", "thrown": "throw",
        "caught": "catch", "dealt": "deal", "fought": "fight", "taught": "teach",
        "children": "child", "men": "man", "women": "woman", "people": "person",
        "feet": "foot", "teeth": "tooth", "mice": "mouse", "geese": "goose",
        "lives": "life", "wives": "wife", "leaves": "leaf", "wolves": "wolf",
        "better": "good", "best": "good", "worse": "bad", "worst": "bad",
        "more": "much", "most": "much", "less": "little", "least": "little",
        "data": "datum", "phenomena": "phenomenon", "criteria": "criterion",
        "analyses": "analysis", "hypotheses": "hypothesis",
    ]

    /// 規則変化の簡易原形化。完璧ではないので画面で手直しできる前提。
    static func lemma(of rawWord: String) -> String {
        var word = rawWord.lowercased()
        if word.hasSuffix("'s") { word = String(word.dropLast(2)) }
        if let hit = irregular[word] { return hit }
        guard word.count > 3 else { return word }

        if word.hasSuffix("ies") {
            return String(word.dropLast(3)) + "y"          // studies -> study
        }
        if word.hasSuffix("ied") {
            return String(word.dropLast(3)) + "y"          // studied -> study
        }
        if word.hasSuffix("ing") {
            var stem = String(word.dropLast(3))
            if stem.hasSuffix("y") && stem.count > 2 {
                // lying -> lie 型は例外が多いのでそのまま
            }
            stem = undouble(stem)                          // running -> run
            if needsE(stem) { stem += "e" }                // making -> make
            return stem
        }
        if word.hasSuffix("ed") {
            var stem = String(word.dropLast(2))
            stem = undouble(stem)                          // stopped -> stop
            if needsE(stem) { stem += "e" }                // liked -> like
            return stem
        }
        if word.hasSuffix("est") && word.count > 5 {
            return undouble(String(word.dropLast(3)))      // biggest -> big
        }
        if word.hasSuffix("er") && word.count > 5 {
            // bigger -> big。ただし teacher 等の名詞も切れるので長さで緩める
            let stem = String(word.dropLast(2))
            if stem.last == stem.dropLast().last { return undouble(stem) }
            return word
        }
        if word.hasSuffix("es") {
            let stem = String(word.dropLast(2))
            if stem.hasSuffix("s") || stem.hasSuffix("x") || stem.hasSuffix("z")
                || stem.hasSuffix("ch") || stem.hasSuffix("sh") {
                return stem                                // watches -> watch
            }
            return String(word.dropLast(1))                // makes -> make
        }
        if word.hasSuffix("s") && !word.hasSuffix("ss") && !word.hasSuffix("us")
            && !word.hasSuffix("is") {
            return String(word.dropLast(1))                // books -> book
        }
        return word
    }

    private static func undouble(_ stem: String) -> String {
        guard stem.count >= 2 else { return stem }
        let last = stem.last!
        let prev = stem[stem.index(stem.endIndex, offsetBy: -2)]
        if last == prev && !"aeiou".contains(last) {
            return String(stem.dropLast(1))
        }
        return stem
    }

    /// 子音+母音+子音で終わる語幹は e を戻す（mak->make, lik->like）。
    /// ただし open, visit のような多音節は対象外にしたいので母音の数を数える。
    private static func needsE(_ stem: String) -> Bool {
        let vowels = stem.filter { "aeiou".contains($0) }.count
        guard vowels == 1, stem.count >= 3 else { return false }
        let chars = Array(stem)
        let n = chars.count
        return !"aeiou".contains(chars[n - 3])
            && "aeiou".contains(chars[n - 2])
            && !"aeiouwxy".contains(chars[n - 1])
    }
}

// MARK: - モデル

struct MiningCard: Identifiable, Codable, Sendable {
    var id: String = UUID().uuidString
    var lemma: String
    var forms: [String]
    var context: String
    var meaning: String
}

private struct MiningState: Codable {
    var text: String
    var section: String
    var cards: [MiningCard]
}

@MainActor
final class MiningStore: ObservableObject {
    @Published var text: String = "" { didSet { scheduleSave() } }
    @Published var section: String = "" { didSet { scheduleSave() } }
    @Published var cards: [MiningCard] = [] { didSet { scheduleSave() } }
    @Published var knownWords: Set<String> = [] {
        didSet { UserDefaults.standard.set(Array(knownWords).sorted(), forKey: "mining.knownWords") }
    }

    private var saveTask: Task<Void, Never>? = nil

    init() {
        if let state = DocStore.load(MiningState.self, from: "mining.json") {
            text = state.text
            section = state.section
            cards = state.cards
        }
        if section.isEmpty {
            let f = DateFormatter()
            f.locale = Locale(identifier: "ja_JP")
            f.dateFormat = "M月d日の長文"
            section = f.string(from: Date())
        }
        knownWords = Set(UserDefaults.standard.stringArray(forKey: "mining.knownWords") ?? [])
    }

    private func scheduleSave() {
        saveTask?.cancel()
        let snapshot = MiningState(text: text, section: section, cards: cards)
        saveTask = Task {
            try? await Task.sleep(nanoseconds: 600_000_000)
            guard !Task.isCancelled else { return }
            DocStore.save(snapshot, to: "mining.json")
        }
    }

    var selectedLemmas: Set<String> { Set(cards.map(\.lemma)) }

    func toggle(word: String, sentence: String) {
        let lemma = Lemmatizer.lemma(of: word)
        if let index = cards.firstIndex(where: { $0.lemma == lemma }) {
            cards.remove(at: index)
        } else {
            cards.append(MiningCard(lemma: lemma, forms: [word.lowercased()],
                                    context: sentence, meaning: ""))
            knownWords.remove(lemma)
        }
    }

    func toggleKnown(word: String) {
        let lemma = Lemmatizer.lemma(of: word)
        if knownWords.contains(lemma) {
            knownWords.remove(lemma)
        } else {
            knownWords.insert(lemma)
            cards.removeAll { $0.lemma == lemma }
        }
    }

    /// 正誤トレーナー形式CSV: 番号,表面,裏面,解説,セクション
    func makeCSV() -> String {
        var lines = ["番号,表面,裏面,解説,セクション"]
        for (index, card) in cards.enumerated() {
            let explanation = card.context.isEmpty
                ? card.forms.joined(separator: " / ")
                : card.context
            let fields = [String(index + 1), card.lemma, card.meaning, explanation, section]
            lines.append(fields.map(csvField).joined(separator: ","))
        }
        return lines.joined(separator: "\n") + "\n"
    }
}

// MARK: - 単語の流れ表示

struct FlowLayout: Layout {
    var spacing: CGFloat = 6

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let maxWidth = proposal.width ?? 320
        var x: CGFloat = 0
        var y: CGFloat = 0
        var rowHeight: CGFloat = 0
        for subview in subviews {
            let size = subview.sizeThatFits(.unspecified)
            if x + size.width > maxWidth, x > 0 {
                x = 0
                y += rowHeight + spacing
                rowHeight = 0
            }
            x += size.width + spacing
            rowHeight = max(rowHeight, size.height)
        }
        return CGSize(width: maxWidth, height: y + rowHeight)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize,
                       subviews: Subviews, cache: inout ()) {
        var x = bounds.minX
        var y = bounds.minY
        var rowHeight: CGFloat = 0
        for subview in subviews {
            let size = subview.sizeThatFits(.unspecified)
            if x + size.width > bounds.maxX, x > bounds.minX {
                x = bounds.minX
                y += rowHeight + spacing
                rowHeight = 0
            }
            subview.place(at: CGPoint(x: x, y: y), proposal: ProposedViewSize(size))
            x += size.width + spacing
            rowHeight = max(rowHeight, size.height)
        }
    }
}

// MARK: - 画面

struct MiningView: View {
    @EnvironmentObject private var store: MiningStore
    @State private var mode: Mode = .unknown
    @State private var shareItem: ShareItem? = nil

    enum Mode: String, CaseIterable {
        case unknown = "未知語を選ぶ"
        case known = "既知語にする"
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: Theme.spaceL) {
                    inputSection
                    if !tokens.isEmpty { wordSection }
                    if !store.cards.isEmpty { cardSection }
                }
                .padding(Theme.spaceM)
            }
            .background(Theme.pageBackground)
            .navigationTitle("長文マイニング")
            .toolbar {
                ToolbarItem(placement: .primaryAction) {
                    Button {
                        exportCSV()
                    } label: {
                        Label("CSV書き出し", systemImage: "square.and.arrow.up")
                    }
                    .disabled(store.cards.isEmpty)
                }
            }
            .sheet(item: $shareItem) { item in
                ShareSheet(items: [item.url])
            }
        }
    }

    private var inputSection: some View {
        VStack(alignment: .leading, spacing: Theme.spaceS) {
            SectionLabel(title: "英文を貼り付け",
                         detail: store.text.isEmpty ? nil : "\(tokens.count)語")
            TextEditor(text: $store.text)
                .scrollContentBackground(.hidden)
                .frame(minHeight: 140)
                .padding(Theme.spaceS)
                .background(Theme.cardBackground)
                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .strokeBorder(Theme.line, lineWidth: 1)
                )
                .autocorrectionDisabled()
                .textInputAutocapitalization(.never)
            HStack(spacing: Theme.spaceM) {
                Picker("モード", selection: $mode) {
                    ForEach(Mode.allCases, id: \.self) { Text($0.rawValue).tag($0) }
                }
                .pickerStyle(.segmented)
            }
            Text(mode == .unknown
                 ? "知らない単語をタップするとカードになります。もう一度タップで外れます。"
                 : "知っている単語をタップすると薄く表示され、次回からも覚えています。")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }

    private var wordSection: some View {
        VStack(alignment: .leading, spacing: Theme.spaceS) {
            SectionLabel(title: "本文", detail: "未知語 \(store.cards.count) / 既知語 \(store.knownWords.count)")
            FlowLayout(spacing: 6) {
                ForEach(Array(tokens.enumerated()), id: \.offset) { _, token in
                    wordChip(token)
                }
            }
            .padding(Theme.spaceM)
            .background(Theme.cardBackground)
            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .strokeBorder(Theme.line, lineWidth: 1)
            )
        }
    }

    private func wordChip(_ token: Token) -> some View {
        let lemma = Lemmatizer.lemma(of: token.word)
        let isSelected = store.selectedLemmas.contains(lemma)
        let isKnown = store.knownWords.contains(lemma)
        return Button {
            switch mode {
            case .unknown: store.toggle(word: token.word, sentence: token.sentence)
            case .known: store.toggleKnown(word: token.word)
            }
        } label: {
            Text(token.word)
                .font(.body)
                .padding(.horizontal, 6)
                .padding(.vertical, 3)
                .foregroundStyle(isSelected ? Color.white : (isKnown ? Color.secondary.opacity(0.55) : Color.primary))
                .background(isSelected ? Theme.accent : Color.clear)
                .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
        }
        .buttonStyle(.plain)
    }

    private var cardSection: some View {
        VStack(alignment: .leading, spacing: Theme.spaceS) {
            SectionLabel(title: "カード", detail: "\(store.cards.count)枚")
            HStack(spacing: Theme.spaceS) {
                Text("セクション名").font(.subheadline).foregroundStyle(.secondary)
                TextField("セクション名", text: $store.section)
                    .textFieldStyle(.roundedBorder)
            }
            ForEach($store.cards) { $card in
                Card {
                    VStack(alignment: .leading, spacing: Theme.spaceS) {
                        HStack(alignment: .firstTextBaseline) {
                            TextField("原形", text: $card.lemma)
                                .font(.headline)
                                .autocorrectionDisabled()
                                .textInputAutocapitalization(.never)
                            Spacer()
                            Button(role: .destructive) {
                                store.cards.removeAll { $0.id == card.id }
                            } label: {
                                Image(systemName: "trash")
                            }
                            .buttonStyle(.plain)
                            .foregroundStyle(.secondary)
                        }
                        TextField("意味（空欄でも書き出せます）", text: $card.meaning)
                            .textFieldStyle(.roundedBorder)
                        if !card.context.isEmpty {
                            Text(card.context)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                }
            }
            Button {
                exportCSV()
            } label: {
                Label("正誤トレーナー用CSVを書き出す", systemImage: "square.and.arrow.up")
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 4)
            }
            .primaryButton()
        }
    }

    private func exportCSV() {
        let csv = store.makeCSV()
        if let url = DocStore.tempFile(name: "seigo-\(store.section).csv",
                                       data: Data(csv.utf8)) {
            shareItem = ShareItem(url: url)
        }
    }

    // MARK: トークン化

    struct Token {
        let word: String
        let sentence: String
    }

    private var tokens: [Token] {
        Self.tokenize(store.text)
    }

    static func tokenize(_ text: String) -> [Token] {
        // 文に分割してから単語を拾う（文脈文をカードに付けるため）
        var sentences: [String] = []
        var current = ""
        for ch in text {
            current.append(ch)
            if ch == "." || ch == "!" || ch == "?" || ch == "\n" {
                let trimmed = current.trimmingCharacters(in: .whitespacesAndNewlines)
                if !trimmed.isEmpty { sentences.append(trimmed) }
                current = ""
            }
        }
        let rest = current.trimmingCharacters(in: .whitespacesAndNewlines)
        if !rest.isEmpty { sentences.append(rest) }

        var result: [Token] = []
        let pattern = "[A-Za-z]+(?:'[A-Za-z]+)?"
        guard let regex = try? NSRegularExpression(pattern: pattern) else { return [] }
        for sentence in sentences {
            let range = NSRange(sentence.startIndex..., in: sentence)
            for match in regex.matches(in: sentence, range: range) {
                if let r = Range(match.range, in: sentence) {
                    result.append(Token(word: String(sentence[r]), sentence: sentence))
                }
            }
        }
        return result
    }
}
