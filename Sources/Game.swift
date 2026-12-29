import AVFoundation
import AppKit

final class Game: NSObject, ObservableObject, AVSpeechSynthesizerDelegate {
    enum Phase: String { case setup, question, countdown, answer, gap, finished }

    static let beeperStart = 10
    static let gapSeconds = 4.0

    // MARK: Settings (remembered between launches)

    private let defaults: UserDefaults
    let decksFolder: URL
    @Published var seconds: Int { didSet { defaults.set(seconds, forKey: "seconds") } }
    @Published var musicVolume: Double { didSet { defaults.set(musicVolume, forKey: "musicVolume"); updateMusicLevel() } }
    @Published var shuffle: Bool { didSet { defaults.set(shuffle, forKey: "shuffle") } }
    @Published var voiceID: String { didSet { defaults.set(voiceID, forKey: "voice") } }
    @Published var deckID: String { didSet { defaults.set(deckID, forKey: "deck") } }

    // MARK: State

    @Published private(set) var decks: [Deck] = []
    @Published private(set) var phase = Phase.setup { didSet { updateMusicLevel(); onPhaseChange?(phase) } }
    @Published private(set) var paused = false
    @Published private(set) var remaining = 0.0
    @Published private(set) var index = 0
    private(set) var cards: [Card] = []
    private(set) var roundSeconds = 30
    let voices: [AVSpeechSynthesisVoice]
    var onPhaseChange: ((Phase) -> Void)?
    var onBeep: ((Int) -> Void)?

    private let synth = AVSpeechSynthesizer()
    private let sound: Sound
    private let muted: Bool
    private var utterance: AVSpeechUtterance?
    private var silentTime = 0.0
    private var lastSecond = 0
    private var lastTick = 0.0
    private var timer: Timer?
    private var activity: NSObjectProtocol?

    var deck: Deck? { decks.first { $0.id == deckID } }
    var card: Card? { cards.indices.contains(index) ? cards[index] : nil }
    var answerVisible: Bool { phase == .answer || phase == .gap }
    var canShowAnswer: Bool { phase == .question || phase == .countdown }

    init(defaults: UserDefaults = .standard, decksFolder: URL, muted: Bool = false) {
        self.defaults = defaults
        self.decksFolder = decksFolder
        self.muted = muted
        defaults.register(defaults: ["seconds": 30, "musicVolume": 0.5, "shuffle": true])
        seconds = min(120, max(5, defaults.integer(forKey: "seconds")))
        musicVolume = defaults.double(forKey: "musicVolume")
        shuffle = defaults.bool(forKey: "shuffle")
        deckID = defaults.string(forKey: "deck") ?? ""

        let language = String((Locale.preferredLanguages.first ?? "en-US").prefix(2))
        let all = AVSpeechSynthesisVoice.speechVoices().filter { !$0.voiceTraits.contains(.isNoveltyVoice) }
        let local = all.filter { $0.language.hasPrefix(language) }
        voices = (local.isEmpty ? all : local).sorted {
            $0.quality.rawValue != $1.quality.rawValue ? $0.quality.rawValue > $1.quality.rawValue : $0.name < $1.name
        }
        let saved = defaults.string(forKey: "voice")
        let best = voices.first
        let preferred = best.map { $0.quality == .default } == true ? voices.first { $0.name.hasPrefix("Samantha") } ?? best : best
        voiceID = voices.contains { $0.identifier == saved } ? saved! : preferred?.identifier ?? ""

        sound = Sound(muted: muted)
        super.init()
        synth.delegate = self
        installSampleDecks()
        reloadDecks()
    }

    // MARK: Decks

    private func installSampleDecks() {
        let fm = FileManager.default
        guard !fm.fileExists(atPath: decksFolder.path) else { return }
        try? fm.createDirectory(at: decksFolder, withIntermediateDirectories: true)
        let bundled = Bundle.main.resourceURL?.appendingPathComponent("Decks")
        for url in bundled.flatMap({ try? fm.contentsOfDirectory(at: $0, includingPropertiesForKeys: nil) }) ?? [] {
            try? fm.copyItem(at: url, to: decksFolder.appendingPathComponent(url.lastPathComponent))
        }
    }

    func reloadDecks() {
        let files = (try? FileManager.default.contentsOfDirectory(at: decksFolder, includingPropertiesForKeys: nil, options: .skipsHiddenFiles)) ?? []
        decks = files.filter { DeckParser.extensions.contains($0.pathExtension.lowercased()) }
            .compactMap(DeckParser.load)
            .sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
        if deck == nil { deckID = decks.first?.id ?? "" }
    }

    func importDecks(_ urls: [URL]) {
        let fm = FileManager.default
        var problems: [String] = []
        for url in urls {
            guard DeckParser.extensions.contains(url.pathExtension.lowercased()),
                  let loaded = DeckParser.load(url), !loaded.cards.isEmpty else {
                problems.append("\(url.lastPathComponent): no cards found. Use a .txt, .tsv or .csv file with one “question;answer” per line.")
                continue
            }
            let destination = decksFolder.appendingPathComponent(url.lastPathComponent)
            if destination.standardizedFileURL != url.standardizedFileURL {
                do {
                    if fm.fileExists(atPath: destination.path) {
                        guard confirmReplace(url.lastPathComponent) else { continue }
                        try fm.trashItem(at: destination, resultingItemURL: nil)
                    }
                    try fm.copyItem(at: url, to: destination)
                } catch {
                    problems.append("\(url.lastPathComponent): \(error.localizedDescription)")
                    continue
                }
            }
            deckID = destination.lastPathComponent
        }
        reloadDecks()
        if !problems.isEmpty {
            let alert = NSAlert()
            alert.messageText = "Some decks couldn’t be added"
            alert.informativeText = problems.joined(separator: "\n\n")
            alert.runModal()
        }
    }

    private func confirmReplace(_ name: String) -> Bool {
        let alert = NSAlert()
        alert.messageText = "Replace “\(name)”?"
        alert.informativeText = "You already have a deck with this name. The old one will move to the Trash."
        alert.addButton(withTitle: "Replace")
        alert.addButton(withTitle: "Cancel")
        return alert.runModal() == .alertFirstButtonReturn
    }

    func chooseDecks() {
        let panel = NSOpenPanel()
        panel.allowsMultipleSelection = true
        panel.message = "Choose trivia decks (.txt, .tsv or .csv)"
        if panel.runModal() == .OK { importDecks(panel.urls) }
    }

    // MARK: Playing

    func start() {
        reloadDecks()
        guard let deck, !deck.cards.isEmpty else { return }
        cards = shuffle ? deck.cards.shuffled() : deck.cards
        index = 0
        paused = false
        if activity == nil {
            activity = ProcessInfo.processInfo.beginActivity(options: [.userInitiated, .idleDisplaySleepDisabled], reason: "Trivia game in progress")
        }
        lastTick = ProcessInfo.processInfo.systemUptime
        timer?.invalidate()
        let t = Timer(timeInterval: 0.05, repeats: true) { [weak self] _ in self?.tick() }
        RunLoop.main.add(t, forMode: .common)
        timer = t
        sound.startMusic()
        askQuestion()
    }

    func endGame() {
        silence()
        stopClock()
        phase = .setup
        reloadDecks()
    }

    func skip() {
        guard phase != .setup, phase != .finished else { return }
        unpause()
        nextCard()
    }

    func showAnswer() {
        guard canShowAnswer else { return }
        unpause()
        giveAnswer(timeUp: false)
    }

    func repeatQuestion() {
        guard phase != .setup, phase != .finished else { return }
        unpause()
        askQuestion()
    }

    func togglePause() {
        guard phase != .setup, phase != .finished else { return }
        paused.toggle()
        if paused {
            synth.pauseSpeaking(at: .immediate)
            sound.pause()
        } else {
            synth.continueSpeaking()
            sound.resume()
        }
    }

    private func unpause() {
        guard paused else { return }
        paused = false
        sound.resume()
    }

    private func askQuestion() {
        guard let card else { return }
        roundSeconds = seconds
        remaining = Double(seconds)
        phase = .question
        speak("Question \(index + 1). \(card.front)")
    }

    private func beginCountdown() {
        roundSeconds = seconds
        remaining = Double(seconds)
        lastSecond = seconds + 1
        phase = .countdown
    }

    private func giveAnswer(timeUp: Bool) {
        guard let card else { return }
        phase = .answer
        if timeUp { sound.playBuzzer() }
        speak((timeUp ? "Time's up! " : "") + "The answer is: \(card.back)", delay: timeUp ? 0.8 : 0.1)
    }

    private func nextCard() {
        if index + 1 < cards.count {
            index += 1
            askQuestion()
        } else {
            phase = .finished
            speak("That's the end of the deck. Thanks for playing!")
        }
    }

    private func speechFinished() {
        utterance = nil
        switch phase {
        case .question: beginCountdown()
        case .answer:
            remaining = Game.gapSeconds
            phase = .gap
        case .finished: stopClock()
        default: break
        }
    }

    private func tick() {
        let now = ProcessInfo.processInfo.systemUptime
        let elapsed = min(now - lastTick, 1)
        lastTick = now
        guard !paused else { return }
        sound.updateFade()

        switch phase {
        case .countdown:
            remaining = max(0, remaining - elapsed)
            let second = Int(remaining.rounded(.up))
            if remaining <= 0 {
                giveAnswer(timeUp: true)
            } else if second < lastSecond {
                lastSecond = second
                if second <= Game.beeperStart {
                    sound.playBeep(urgent: second <= 3)
                    onBeep?(second)
                }
            }
        case .gap:
            remaining -= elapsed
            if remaining <= 0 { nextCard() }
        case .question, .answer, .finished:
            // Keep the game moving if the system voice ever fails to report that it finished.
            silentTime = synth.isSpeaking ? 0 : silentTime + elapsed
            if silentTime > 4 { speechFinished() }
        case .setup: break
        }
    }

    private func updateMusicLevel() {
        let volume = Float(musicVolume)
        sound.targetLevel = phase == .countdown ? volume : volume * 0.2
    }

    private func stopClock() {
        timer?.invalidate()
        timer = nil
        sound.stop()
        if let activity { ProcessInfo.processInfo.endActivity(activity) }
        activity = nil
    }

    // MARK: Speech

    private func silence() {
        utterance = nil
        paused = false
        synth.stopSpeaking(at: .immediate)
    }

    private func speak(_ text: String, delay: Double = 0.1) {
        silence()
        silentTime = 0
        let spoken = text.replacingOccurrences(of: "_{2,}", with: " blank ", options: .regularExpression)
        let u = AVSpeechUtterance(string: spoken)
        u.voice = AVSpeechSynthesisVoice(identifier: voiceID)
        u.rate = AVSpeechUtteranceDefaultSpeechRate * 0.95
        u.preUtteranceDelay = delay
        if muted { u.volume = 0 }
        utterance = u
        synth.speak(u)
    }

    func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didFinish finished: AVSpeechUtterance) {
        DispatchQueue.main.async {
            if finished === self.utterance { self.speechFinished() }
        }
    }
}
