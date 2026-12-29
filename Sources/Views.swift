import SwiftUI

enum Theme {
    static let felt = Color(red: 0.05, green: 0.20, blue: 0.21)
    static let raised = Color(red: 0.09, green: 0.28, blue: 0.29)
    static let cream = Color(red: 0.98, green: 0.95, blue: 0.87)
    static let muted = Color(red: 0.66, green: 0.77, blue: 0.74)
    static let gold = Color(red: 0.97, green: 0.74, blue: 0.28)
    static let coral = Color(red: 1.0, green: 0.47, blue: 0.38)
}

struct RootView: View {
    @ObservedObject var game: Game

    var body: some View {
        ZStack {
            Theme.felt.ignoresSafeArea()
            if game.phase == .setup { SetupView(game: game) } else { PlayView(game: game) }
        }
        .foregroundStyle(Theme.cream)
        .fontDesign(.rounded)
        .tint(Theme.gold)
        .frame(minWidth: 760, minHeight: 560)
        .preferredColorScheme(.dark)
        .dropDestination(for: URL.self) { urls, _ in
            guard game.phase == .setup else { return false }
            game.importDecks(urls)
            return true
        }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            if game.phase == .setup { game.reloadDecks() }
        }
    }
}

struct BigButton: ButtonStyle {
    var primary = false
    @Environment(\.isEnabled) private var enabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 20, weight: .semibold, design: .rounded))
            .padding(.horizontal, 28)
            .padding(.vertical, 14)
            .foregroundStyle(primary ? Theme.felt : Theme.cream)
            .background(primary ? Theme.gold : Theme.raised, in: RoundedRectangle(cornerRadius: 12))
            .opacity(enabled ? (configuration.isPressed ? 0.75 : 1) : 0.35)
    }
}

struct SetupView: View {
    @ObservedObject var game: Game

    var body: some View {
        VStack(alignment: .leading, spacing: 32) {
            Text("Trivia Night").font(.system(size: 52, weight: .bold, design: .rounded))

            Grid(alignment: .leading, horizontalSpacing: 28, verticalSpacing: 22) {
                GridRow {
                    label("Deck")
                    VStack(alignment: .leading, spacing: 8) {
                        if game.decks.isEmpty {
                            Text("No decks yet. Drop a deck file here or add one.")
                        } else {
                            Picker("Deck", selection: $game.deckID) {
                                ForEach(game.decks) { Text($0.name).tag($0.id) }
                            }
                            .labelsHidden()
                        }
                        Text(deckSummary).font(.callout).foregroundStyle(Theme.muted)
                        HStack {
                            Button("Add Deck…") { game.chooseDecks() }
                            Button("Open Decks Folder") { NSWorkspace.shared.open(game.decksFolder) }
                        }
                    }
                }
                GridRow {
                    label("Timer")
                    HStack(spacing: 16) {
                        Slider(value: Binding(get: { Double(game.seconds) }, set: { game.seconds = Int($0) }), in: 5...120, step: 5)
                            .labelsHidden()
                            .accessibilityLabel("Timer")
                        Text("\(game.seconds) sec").monospacedDigit().frame(width: 70, alignment: .trailing)
                    }
                }
                GridRow {
                    label("Music")
                    Slider(value: $game.musicVolume, in: 0...1).accessibilityLabel("Music volume")
                }
                GridRow {
                    label("Voice")
                    Picker("Voice", selection: $game.voiceID) {
                        ForEach(game.voices, id: \.identifier) { Text("\($0.name) (\($0.language))").tag($0.identifier) }
                    }
                    .labelsHidden()
                }
                GridRow {
                    label("Order")
                    Toggle("Shuffle the cards", isOn: $game.shuffle)
                }
            }
            .font(.system(size: 17, design: .rounded))

            Button("Start Game") { game.start() }
                .buttonStyle(BigButton(primary: true))
                .keyboardShortcut(.defaultAction)
                .disabled(game.deck?.cards.isEmpty ?? true)
        }
        .frame(maxWidth: 560)
        .padding(40)
    }

    private func label(_ text: String) -> some View {
        Text(text).fontWeight(.semibold).gridColumnAlignment(.leading)
    }

    private var deckSummary: String {
        guard let deck = game.deck else { return "One card per line: question;answer" }
        if deck.cards.isEmpty { return "No cards found. Each line should be question;answer" }
        let cards = "\(deck.cards.count) card\(deck.cards.count == 1 ? "" : "s")"
        return deck.skipped == 0 ? cards : "\(cards), \(deck.skipped) unreadable line\(deck.skipped == 1 ? "" : "s") skipped"
    }
}

struct PlayView: View {
    @ObservedObject var game: Game

    var body: some View {
        VStack(spacing: 24) {
            HStack {
                Button("End Game") { game.endGame() }.keyboardShortcut(.cancelAction)
                Spacer()
                if game.phase != .finished {
                    Text("Card \(game.index + 1) of \(game.cards.count)").foregroundStyle(Theme.muted)
                    Spacer()
                    Stepper("Timer: \(game.seconds) sec", value: $game.seconds, in: 5...120, step: 5).monospacedDigit()
                }
            }
            .font(.system(size: 16, design: .rounded))

            if game.phase == .finished { finished } else { round }
        }
        .padding(32)
    }

    private var finished: some View {
        VStack(spacing: 28) {
            Spacer()
            Text("That’s the whole deck!").font(.system(size: 52, weight: .bold, design: .rounded))
            HStack(spacing: 16) {
                Button("Play Again") { game.start() }.buttonStyle(BigButton(primary: true)).keyboardShortcut(.defaultAction)
                Button("Choose Another Deck") { game.endGame() }.buttonStyle(BigButton())
            }
            Spacer()
        }
    }

    private var round: some View {
        VStack(spacing: 24) {
            Spacer(minLength: 0)
            Text(game.card?.front ?? "")
                .font(.system(size: 46, weight: .semibold, design: .rounded))
                .minimumScaleFactor(0.35)
                .multilineTextAlignment(.center)
                .frame(maxWidth: 1000)
            Spacer(minLength: 0)
            Group {
                if game.answerVisible {
                    Text(game.card?.back ?? "")
                        .font(.system(size: 60, weight: .bold, design: .rounded))
                        .minimumScaleFactor(0.35)
                        .multilineTextAlignment(.center)
                        .foregroundStyle(Theme.gold)
                } else {
                    clock
                }
            }
            .frame(height: 190)
            Spacer(minLength: 0)
            HStack(spacing: 16) {
                Button("Show Answer") { game.showAnswer() }
                    .buttonStyle(BigButton(primary: true))
                    .keyboardShortcut("a", modifiers: [])
                    .disabled(!game.canShowAnswer)
                Button("Skip Card") { game.skip() }
                    .buttonStyle(BigButton())
                    .keyboardShortcut("s", modifiers: [])
                Button(game.paused ? "Resume" : "Pause") { game.togglePause() }
                    .buttonStyle(BigButton())
                    .keyboardShortcut(.space, modifiers: [])
            }
            Button("Repeat Question") { game.repeatQuestion() }
                .buttonStyle(.plain)
                .foregroundStyle(Theme.muted)
                .keyboardShortcut("r", modifiers: [])
            Text("Keys: A answer, S skip, Space pause, R repeat")
                .font(.callout)
                .foregroundStyle(Theme.muted)
        }
    }

    private var clock: some View {
        let urgent = game.phase == .countdown && game.remaining <= Double(Game.beeperStart)
        let color = urgent ? Theme.coral : Theme.gold
        return ZStack {
            Circle().stroke(Theme.raised, lineWidth: 12)
            Circle()
                .trim(from: 0, to: game.remaining / Double(max(1, game.roundSeconds)))
                .stroke(color, style: StrokeStyle(lineWidth: 12, lineCap: .round))
                .rotationEffect(.degrees(-90))
            Text("\(Int(game.remaining.rounded(.up)))")
                .font(.system(size: 72, weight: .bold, design: .rounded))
                .monospacedDigit()
                .foregroundStyle(game.phase == .countdown ? color : Theme.muted)
        }
        .frame(width: 176, height: 176)
        .accessibilityElement()
        .accessibilityLabel("\(Int(game.remaining.rounded(.up))) seconds left")
    }
}
