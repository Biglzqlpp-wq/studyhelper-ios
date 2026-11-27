import Foundation
import Combine

/// 精听数据入口：随包素材保证离线可练，在线只覆盖进度与判分，不覆盖本地答案。
@MainActor
final class ListeningStore: ObservableObject {
    static let shared = ListeningStore()

    @Published private(set) var state = ListeningProgress()
    @Published private(set) var books: [ListeningBook] = []
    @Published private(set) var bookCounts: [String: Int] = [:]
    @Published private(set) var materials: [ListeningMaterial] = []
    @Published private(set) var sourceLabel = "随包素材"
    @Published private(set) var loading = false
    @Published private(set) var answering = false
    @Published private(set) var todayTickSeconds = 0
    @Published private(set) var errorText: String?

    private weak var store: LocalStore?
    private weak var sync: SyncEngine?
    private let bank = ListeningBank.bundled ?? ListeningBank()
    private var endpoint: ListeningAPI.Endpoint?
    private var flushing = false
    private var loadGeneration = 0
    private var unsavedSeconds = 0
    private var dayKey = VocabDate.key()

    private init() {}

    var todaySeconds: Int { todayTickSeconds }
    var targetSeconds: Int { ListeningProgress.targetSeconds }
    var todayProgress: Double { min(1, Double(todayTickSeconds) / Double(targetSeconds)) }
    var totalSeconds: Int { state.secondsByDay.values.reduce(0, +) + unsavedSeconds }
    var heardInBook: Int { materials.filter { $0.heard }.count }
    func materialsCount(for book: String) -> Int { bookCounts[book] ?? 0 }
    var streakDays: Int {
        var day = VocabDate.key()
        var count = 0
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd"
        for _ in 0..<180 {
            guard let date = formatter.date(from: day) else { break }
            if (state.secondsByDay[day] ?? 0) > 0 || (day == dayKey && unsavedSeconds > 0) {
                count += 1
            } else if count > 0 || day != VocabDate.key() {
                break
            }
            guard let previous = Calendar.current.date(byAdding: .day, value: -1, to: date) else { break }
            day = formatter.string(from: previous)
        }
        return count
    }

    func prepare(store: LocalStore, sync: SyncEngine) {
        self.store = store
        self.sync = sync
        endpoint = nil
        reload()
    }

    func reload() {
        guard let store else { return }
        state = ListeningProgress(raw: store.rawValue(forKey: "ios.listening"))
        dayKey = VocabDate.key()
        todayTickSeconds = state.seconds(on: dayKey)
        unsavedSeconds = 0
        loadOffline(book: state.selectedBook)
    }

    /// 进入页面或切换教材时调用。先显示随包内容，网络结果到了再合并。
    func load(book: String? = nil, forceOnline: Bool = true) async {
        guard let sync else { return }
        loadGeneration += 1
        let generation = loadGeneration
        let requested = book ?? state.selectedBook
        state.selectedBook = requested
        state.touch()
        saveState()
        loadOffline(book: requested)
        loading = false
        sourceLabel = "随包素材"
        errorText = nil

        guard forceOnline, let remote = await sync.examEndpoint() else { return }
        guard generation == loadGeneration else { return }
        let endpoint = ListeningAPI.Endpoint(baseURL: remote.baseURL, user: remote.user, token: remote.token)
        self.endpoint = endpoint
        loading = true
        defer { if generation == loadGeneration { loading = false } }
        do {
            let response = try await ListeningAPI.load(endpoint, book: requested)
            guard generation == loadGeneration else { return }
            await flushPending(endpoint: endpoint)
            guard generation == loadGeneration else { return }
            apply(response)
            sourceLabel = "服务端已同步"
        } catch {
            guard generation == loadGeneration else { return }
            sourceLabel = "随包素材 · 离线可用"
            if case APIError.unauthorized = error {
                errorText = "登录凭据已失效，当前离线使用随包素材。"
            }
        }
    }

    func retrySync() async { await load(book: state.selectedBook) }

    func syncPending() async {
        var active = endpoint
        if active == nil, let remote = await sync?.examEndpoint() {
            active = ListeningAPI.Endpoint(baseURL: remote.baseURL, user: remote.user, token: remote.token)
        }
        if let active {
            endpoint = active
            await flushPending(endpoint: active)
        }
    }

    func selectMaterial(_ id: String) {
        guard materials.contains(where: { $0.id == id }) else { return }
        state.lastMaterialID = id
        state.touch()
        saveState()
    }

    /// 只有真正播放或跟读的秒数才计入每日 10 分钟。
    func activeSecond() {
        let today = VocabDate.key()
        if today != dayKey {
            saveState()
            dayKey = today
            todayTickSeconds = state.seconds(on: today)
            unsavedSeconds = 0
        }
        state.addSecond(on: today)
        todayTickSeconds += 1
        unsavedSeconds += 1
        if unsavedSeconds >= 5 { saveState() }
    }

    /// 离开页面、切换后台时结算零头，避免不足 5 秒的练习丢失。
    func flushActivity() {
        guard unsavedSeconds > 0 else { return }
        saveState()
    }

    func markHeard(_ id: String) {
        guard !materials.contains(where: { $0.id == id && $0.heard }) else { return }
        state.markHeard(id)
        saveState()
        rebuildMaterials()
    }

    func answer(_ material: ListeningMaterial, choice: Int) async -> ListeningAnswerResult? {
        guard !answering, material.opts.indices.contains(choice) else { return nil }
        answering = true
        defer { answering = false }

        state.answer(material.id, choice: choice)
        state.markHeard(material.id)
        saveState()
        rebuildMaterials()

        let fallback = localAnswer(material, choice: choice)
        if let fallback {
            state.answerResults[material.id] = fallback
            saveState()
            rebuildMaterials()
        }
        if let endpoint {
            do {
                let response = try await ListeningAPI.action(endpoint, action: "answer",
                                                             id: material.id, choice: choice)
                if let result = response.lastAnswer {
                    state.answerResults[material.id] = result
                    state.pendingAnswers.removeValue(forKey: material.id)
                    state.pendingHeard.removeAll { $0 == material.id }
                    state.touch()
                    saveState()
                    applyAnswer(result, to: material)
                    return result
                }
            } catch {
                errorText = "作答已保存在本机，联网后会自动补报判定。"
            }
        }
        return fallback
    }

    func lookupWord(_ token: ListeningWordToken) -> VocabWord? {
        let key = token.key
        guard !key.isEmpty else { return nil }
        return VocabLibrary.group(VocabLibrary.groupKey(for: key))
            .first { $0.id.lowercased() == key || $0.word.lowercased() == key }
    }

    /// 点词入短期词表；已有词不重复添加。返回 false 时页面提示「已在词表」。
    @discardableResult
    func addWord(_ token: ListeningWordToken, sentence: String) -> Bool {
        let key = token.key
        guard !key.isEmpty, let store else { return false }
        let existing = ShortVocabStore.load(from: store.rawValue(forKey: "ios.vocabShort"))
        let id = ShortVocabStore.prefix + key
        guard !existing.contains(where: { $0.id == id }) else { return false }
        let found = lookupWord(token)
        let word = VocabWord(word: found?.word ?? token.word,
                             phonetic: found?.phonetic ?? "",
                             pos: found?.pos ?? "",
                             cn: found?.cn ?? "词库暂无释义，可在短期词表补充",
                             examples: found?.examples ?? [sentence],
                             id: id)
        store.setRawValue(ShortVocabStore.payload(existing + [word]), forKey: "ios.vocabShort")
        return true
    }

    // MARK: - 私有

    private func loadOffline(book: String) {
        let selected = bank.books.contains { $0.id == book } ? book : (bank.books.first?.id ?? "rjb1")
        if selected != state.selectedBook { state.selectedBook = selected }
        books = bank.books
        bookCounts = Dictionary(uniqueKeysWithValues: bank.books.map { book in
            (book.id, bank.items.filter { $0.book == book.id }.count)
        })
        let list = bank.items.filter { $0.book == selected }
        materials = list.map { localize($0) }
            .sorted { ($0.heard ? 1 : 0) < ($1.heard ? 1 : 0) }
    }

    private func rebuildMaterials() {
        let order = materials.map(\.id)
        let current = Dictionary(uniqueKeysWithValues: materials.map { ($0.id, $0) })
        let bundled = Dictionary(uniqueKeysWithValues: bank.items.map { ($0.id, $0) })
        var rebuilt = order.compactMap { id -> ListeningMaterial? in
            guard let seed = current[id] ?? bundled[id] else { return nil }
            return localize(seed)
        }
        if rebuilt.isEmpty {
            rebuilt = bank.items.filter { $0.book == state.selectedBook }.map { localize($0) }
        }
        materials = rebuilt
    }

    private func localize(_ seed: ListeningMaterial) -> ListeningMaterial {
        var item = seed
        item.heard = state.heard[item.id] != nil || seed.heard
        item.heardAt = state.heard[item.id] ?? seed.heardAt
        if let choice = state.answers[item.id], item.opts.indices.contains(choice) {
            item.answered = true
            if let result = state.answerResults[item.id] {
                item.lastCorrect = result.correct
                item.ans = result.ans
            } else if let answer = item.ans {
                item.lastCorrect = choice == answer
            }
        }
        return item
    }

    private func apply(_ response: ListeningAPIResponse) {
        let progress = ListeningProgress(raw: store?.rawValue(forKey: "ios.listening"))
        if !progress.updatedAt.isEmpty, progress.updatedAt > state.updatedAt { state = progress }
        if let book = response.book, !book.isEmpty { state.selectedBook = book }

        if !response.books.isEmpty {
            books = response.books.map {
                ListeningBook(id: $0.id, name: $0.name, publisher: $0.publisher, stage: $0.stage)
            }
            bookCounts = Dictionary(uniqueKeysWithValues: response.books.map { ($0.id, $0.count) })
        }
        let seeds = Dictionary(uniqueKeysWithValues: bank.items.map { ($0.id, $0) })
        var merged: [ListeningMaterial] = []
        var seen = Set<String>()
        for var remote in response.items where !remote.id.isEmpty && !remote.text.isEmpty {
            seen.insert(remote.id)
            if let seed = seeds[remote.id] {
                if remote.book.isEmpty { remote.book = seed.book }
                if remote.unit.isEmpty { remote.unit = seed.unit }
                if remote.zh.isEmpty { remote.zh = seed.zh }
                if remote.q.isEmpty { remote.q = seed.q }
                if remote.opts.isEmpty { remote.opts = seed.opts }
                if remote.ans == nil { remote.ans = seed.ans }
            }
            if remote.heard { state.heard[remote.id] = remote.heardAt ?? ListeningProgress.stamp() }
            if let result = state.answerResults[remote.id] {
                remote.answered = true
                remote.lastCorrect = result.correct
                remote.ans = result.ans
            }
            if let choice = state.answers[remote.id], remote.opts.indices.contains(choice) {
                remote.answered = true
                remote.lastCorrect = remote.ans.map { choice == $0 }
            }
            merged.append(remote)
        }
        // 新服务端素材缺失时仍回退随包内容；已下线素材不长期占住列表。
        if merged.isEmpty {
            merged = bank.items.filter { $0.book == state.selectedBook }.map { localize($0) }
        } else {
            let localOnly = bank.items.filter { $0.book == state.selectedBook && !seen.contains($0.id) }
            merged.append(contentsOf: localOnly.map { localize($0) })
        }
        state.touch()
        saveState()
        materials = merged.sorted { ($0.heard ? 1 : 0) < ($1.heard ? 1 : 0) }
        todayTickSeconds = state.seconds(on: dayKey)
    }

    private func flushPending(endpoint: ListeningAPI.Endpoint) async {
        guard !flushing, (!state.pendingHeard.isEmpty || !state.pendingAnswers.isEmpty) else { return }
        flushing = true
        defer { flushing = false }
        var heardOK = Set<String>()
        var answersOK = Set<String>()
        for id in state.pendingHeard {
            if (try? await ListeningAPI.action(endpoint, action: "heard", id: id)) != nil { heardOK.insert(id) }
        }
        for (id, choice) in state.pendingAnswers {
            if let response = try? await ListeningAPI.action(endpoint, action: "answer", id: id, choice: choice),
               let result = response.lastAnswer {
                state.answerResults[id] = result
                answersOK.insert(id)
            }
        }
        state.pendingHeard.removeAll { heardOK.contains($0) || answersOK.contains($0) }
        for id in answersOK { state.pendingAnswers.removeValue(forKey: id) }
        state.prunePending()
        state.touch()
        saveState()
        rebuildMaterials()
    }

    private func localAnswer(_ material: ListeningMaterial, choice: Int) -> ListeningAnswerResult? {
        guard let answer = material.ans, material.opts.indices.contains(answer) else { return nil }
        return ListeningAnswerResult(id: material.id, correct: answer == choice, ans: answer,
                                     choice: choice, zh: material.zh, text: material.text)
    }

    private func applyAnswer(_ result: ListeningAnswerResult, to material: ListeningMaterial) {
        guard let index = materials.firstIndex(where: { $0.id == result.id }) else { return }
        materials[index].answered = true
        materials[index].heard = true
        materials[index].lastCorrect = result.correct
    }

    private func saveState() {
        state.prunePending()
        state = ListeningProgress(raw: state.payload)
        store?.setRawValue(state.payload, forKey: "ios.listening")
        unsavedSeconds = 0
        todayTickSeconds = state.seconds(on: dayKey) + unsavedSeconds
    }
}
