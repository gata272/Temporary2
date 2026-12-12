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
    @State private var emphasizeUnknown = false
    @State private var timerStart: Date? = nil
    @State private var timerResult: String? = nil
    @State private var lastDeleted: (card: MiningCard, index: Int)? = nil
    @State private var undoTask: Task<Void, Never>? = nil
    @State private var exportFailed = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @ScaledMetric(relativeTo: .body) private var chipHitHeight: CGFloat = 44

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
            .overlay(alignment: .bottom) { undoBar }
            .sheet(item: $shareItem) { item in
                ShareSheet(items: [item.url])
            }
            .alert("CSVを書き出せませんでした", isPresented: $exportFailed) {
                Button("閉じる", role: .cancel) {}
            } message: {
                Text("空き容量を確かめて、もう一度「正誤トレーナー用CSVを書き出す」を押してください。カードはそのまま残っています。")
            }
        }
    }

    private var inputSection: some View {
        VStack(alignment: .leading, spacing: Theme.spaceS) {
            SectionLabel(title: "英文を貼り付け",
                         detail: store.text.isEmpty ? nil : "\(tokens.count)語")
            TextEditor(text: $store.text)
                .scrollContentBackground(.hidden)
                .font(.body)
                .lineSpacing(4)
                .frame(minHeight: 140)
                .overlay(alignment: .topLeading) {
                    if store.text.isEmpty {
                        Text("長文を貼り付けると、下に単語ごとの本文が出ます。知らない単語をタップしてカードにできます。")
                            .font(.body)
                            .foregroundStyle(.secondary)
                            .padding(.top, Theme.spaceS)
                            .padding(.leading, 5)
                            .allowsHitTesting(false)
                    }
                }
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
            timerRow
        }
    }

    /// 読解タイマー。読み始める前に開始し、読み終わったら止めるとwpmが出る。
    private var timerRow: some View {
        HStack(spacing: Theme.spaceM) {
            if let start = timerStart {
                TimelineView(.periodic(from: start, by: 1)) { context in
                    Text(elapsedText(from: start, to: context.date))
                        .font(.body.monospacedDigit())
                }
                Button("読み終わった") { finishTimer(start: start) }
                    .buttonStyle(.bordered)
                    .tint(Theme.accent)
            } else {
                Button {
                    timerResult = nil
                    timerStart = Date()
                } label: {
                    Label("読解タイマーを開始", systemImage: "timer")
                }
                .buttonStyle(.bordered)
                .tint(Theme.accent)
                .disabled(tokens.isEmpty)
                if let timerResult {
                    Text(timerResult)
                        .font(.subheadline.monospacedDigit())
                        .foregroundStyle(.secondary)
                }
            }
            Spacer()
        }
        .frame(minHeight: 44)
    }

    private func elapsedText(from start: Date, to end: Date) -> String {
        let seconds = max(0, Int(end.timeIntervalSince(start)))
        return String(format: "%d:%02d", seconds / 60, seconds % 60)
    }

    private func finishTimer(start: Date) {
        let seconds = Date().timeIntervalSince(start)
        timerStart = nil
        guard seconds >= 5, !tokens.isEmpty else {
            timerResult = "5秒以上読んでから止めると、速さが出ます"
            return
        }
        let wpm = Int((Double(tokens.count) / seconds * 60).rounded())
        timerResult = "\(elapsedText(from: start, to: Date()))で\(tokens.count)語、\(wpm) wpm"
    }

    private var wordSection: some View {
        VStack(alignment: .leading, spacing: Theme.spaceS) {
            SectionLabel(title: "本文", detail: "カード\(store.cards.count)枚、既知語\(store.knownWords.count)語")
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
            Toggle("未知語を際立たせる", isOn: $emphasizeUnknown)
                .font(.subheadline)
                .tint(Theme.accent)
                .frame(minHeight: 44)
        }
    }

    private func wordChip(_ token: Token) -> some View {
        let lemma = Lemmatizer.lemma(of: token.word)
        let isSelected = store.selectedLemmas.contains(lemma)
        let isKnown = store.knownWords.contains(lemma)
        let isUnknown = !isSelected && !isKnown
        return Button {
            withAnimation(reduceMotion ? nil : .easeOut(duration: 0.2)) {
                switch mode {
                case .unknown: store.toggle(word: token.word, sentence: token.sentence)
                case .known: store.toggleKnown(word: token.word)
                }
            }
        } label: {
            Text(token.word)
                .font(.body.weight(emphasizeUnknown && isUnknown ? .semibold : .regular))
                .padding(.horizontal, 6)
                .padding(.vertical, 3)
                .foregroundStyle(isSelected ? Color.white
                                 : isKnown ? Color.secondary.opacity(emphasizeUnknown ? 0.35 : 0.55)
                                 : Color.primary)
                .background(isSelected ? Theme.accent : Color.clear)
                .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                .frame(minHeight: chipHitHeight)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(isSelected ? "\(token.word)、カードに入っています"
                            : isKnown ? "\(token.word)、既知語" : token.word)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    private var cardSection: some View {
        VStack(alignment: .leading, spacing: Theme.spaceS) {
            SectionLabel(title: "カード", detail: "\(store.cards.count)枚")
            Text("意味は空欄でも書き出せます。原形が違うときは見出しを直してください。")
                .font(.caption)
                .foregroundStyle(.secondary)
            HStack(spacing: Theme.spaceS) {
                Text("セクション名").font(.subheadline).foregroundStyle(.secondary)
                TextField("例: 12月12日の長文", text: $store.section)
                    .textFieldStyle(.roundedBorder)
                    .frame(minHeight: 44)
            }
            ForEach($store.cards) { $card in
                Card {
                    VStack(alignment: .leading, spacing: Theme.spaceS) {
                        HStack(alignment: .firstTextBaseline) {
                            TextField("原形", text: $card.lemma)
                                .font(.title3.weight(.semibold))
                                .autocorrectionDisabled()
                                .textInputAutocapitalization(.never)
                            Spacer()
                            Button(role: .destructive) {
                                deleteCard(id: card.id)
                            } label: {
                                Image(systemName: "trash")
                                    .frame(width: 44, height: 44)
                                    .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .foregroundStyle(.secondary)
                            .accessibilityLabel("\(card.lemma)のカードを削除")
                        }
                        TextField("意味の例: 〜を弱める", text: $card.meaning)
                            .textFieldStyle(.roundedBorder)
                        if !card.context.isEmpty {
                            Text(card.context)
                                .font(.caption)
                                .lineSpacing(3)
                                .foregroundStyle(.secondary)
                                .textSelection(.enabled)
                        }
                    }
                }
            }
            Button {
                exportCSV()
            } label: {
                Label("正誤トレーナー用CSVを書き出す", systemImage: "square.and.arrow.up")
                    .frame(maxWidth: .infinity, minHeight: 44)
            }
            .primaryButton()
        }
    }

    /// 削除は確認ダイアログではなく、取り消しで戻せる形にする。
    @ViewBuilder
    private var undoBar: some View {
        if let lastDeleted {
            HStack(spacing: Theme.spaceM) {
                Text("「\(lastDeleted.card.lemma)」のカードを削除しました")
                    .font(.subheadline)
                    .lineLimit(1)
                Button("取り消す") { restoreDeleted() }
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(Theme.accent)
                    .frame(minHeight: 44)
            }
            .padding(.horizontal, Theme.spaceM)
            .background(Theme.cardBackground)
            .clipShape(Capsule())
            .overlay(Capsule().strokeBorder(Theme.line, lineWidth: 1))
            .padding(.horizontal, Theme.spaceM)
            .padding(.bottom, Theme.spaceS)
            .transition(reduceMotion ? .opacity : .move(edge: .bottom).combined(with: .opacity))
        }
    }

    private func deleteCard(id: String) {
        guard let index = store.cards.firstIndex(where: { $0.id == id }) else { return }
        let removed = store.cards[index]
        withAnimation(reduceMotion ? nil : .easeOut(duration: 0.2)) {
            store.cards.remove(at: index)
            lastDeleted = (card: removed, index: index)
        }
        undoTask?.cancel()
        undoTask = Task {
            try? await Task.sleep(nanoseconds: 6_000_000_000)
            guard !Task.isCancelled else { return }
            withAnimation(reduceMotion ? nil : .easeOut(duration: 0.15)) {
                lastDeleted = nil
            }
        }
    }

    private func restoreDeleted() {
        guard let lastDeleted else { return }
        undoTask?.cancel()
        withAnimation(reduceMotion ? nil : .easeOut(duration: 0.2)) {
            store.cards.insert(lastDeleted.card,
                               at: min(lastDeleted.index, store.cards.count))
            self.lastDeleted = nil
        }
    }

    private func exportCSV() {
        let csv = store.makeCSV()
        if let url = DocStore.tempFile(name: "seigo-\(store.section).csv",
                                       data: Data(csv.utf8)) {
            shareItem = ShareItem(url: url)
        } else {
            exportFailed = true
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
