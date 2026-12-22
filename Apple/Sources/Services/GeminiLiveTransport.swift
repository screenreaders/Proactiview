import Foundation

struct GeminiLiveGreetingDispatchPolicy {
    private var initialSetupClaimed = false

    mutating func claim(setupComplete: Bool) -> Bool {
        guard setupComplete, !initialSetupClaimed else { return false }
        initialSetupClaimed = true
        return true
    }

    mutating func resetForNewConnection() {
        initialSetupClaimed = false
    }
}

/// Keeps API-key rotation restricted to a confirmed pre-setup HTTP 402.
enum GeminiLiveAPIKeyAttemptChain {
    static func shouldTryNextKey(
        statusCode: Int?,
        setupComplete: Bool,
        isResuming: Bool,
        hasNextKey: Bool
    ) -> Bool {
        GeminiAPIKeyFailoverPolicy.shouldTryNextKey(
            statusCode: statusCode,
            setupComplete: setupComplete,
            isResuming: isResuming,
            hasNextKey: hasNextKey
        )
    }

    static func allKeysRejected(
        statusCode: Int?,
        setupComplete: Bool,
        isResuming: Bool,
        hasNextKey: Bool
    ) -> Bool {
        statusCode == 402 && !setupComplete && !isResuming && !hasNextKey
    }
}

actor GeminiLiveTransport {
    enum Event: Sendable {
        case connected
        case apiKeyActivated(Int)
        case reconnecting
        case inputTranscript(String)
        case outputTranscript(String)
        case audio(Data)
        case interrupted
        case turnComplete
        case toolRequested(GeminiServerMessage.ToolCall)
        case serverInputModalities([String])
        case mediaDropped(String, Int)
        case mediaSent(String, Int)
        case mediaMetrics(String)
        case ended
    }

    private var socket: URLSessionWebSocketTask?
    private var receiveTask: Task<Void, Never>?
    private var continuation: AsyncThrowingStream<Event, Error>.Continuation?
    private var configuration: GeminiLiveConfiguration?
    private var apiKeys: [String] = []
    private var activeAPIKeyIndex = 0
    private var resumptionHandle: String?
    private var greetingDispatch = GeminiLiveGreetingDispatchPolicy()
    private var reconnectAttempts = 0
    private var closed = false
    private var ready = false
    private struct QueuedMedia: Sendable {
        let data: Data
        let kind: String
        let enqueuedAt: TimeInterval
    }
    private var mediaQueue: [QueuedMedia] = []
    private var queuedMediaBytes = 0
    private var drainingMedia = false
    private var droppedAudio = 0
    private var droppedVideo = 0
    private var mediaGeneration = 0
    private var sentAudio = 0
    private var sentVideo = 0
    private var enqueuedAudio = 0
    private var lastVideoFrameUptime: TimeInterval?

    func eventStream() -> AsyncThrowingStream<Event, Error> {
        AsyncThrowingStream { continuation in
            self.continuation = continuation
            continuation.onTermination = { [weak self] _ in
                Task { await self?.close() }
            }
        }
    }

    func connect(apiKey: String, configuration: GeminiLiveConfiguration) async throws {
        try await connect(apiKeys: [apiKey], configuration: configuration)
    }

    func connect(apiKeys: [String], configuration: GeminiLiveConfiguration) async throws {
        let normalizedKeys = try GeminiAPIKeyFileParser.normalize(apiKeys)
        await closeSocketOnly()
        lastVideoFrameUptime = nil
        self.apiKeys = normalizedKeys
        activeAPIKeyIndex = 0
        self.configuration = configuration
        resumptionHandle = nil
        greetingDispatch.resetForNewConnection()
        reconnectAttempts = 0
        closed = false
        try await openSocket()
    }

    func currentAPIKeyIndex() -> Int {
        activeAPIKeyIndex
    }

    func sendAudio(_ pcm: Data) {
        do {
            enqueueMedia(
                try GeminiLiveConfiguration.realtimeAudioMessage(pcm),
                limit: 128 * 1_024,
                kind: "audio"
            )
        } catch {
            continuation?.finish(throwing: error)
        }
    }

    func finishAudioStream() async throws {
        try await send(GeminiLiveConfiguration.audioStreamEndMessage())
    }

    func sendText(_ text: String) async throws {
        guard ready else { throw GeminiLiveError.disconnected }
        try await send(GeminiLiveConfiguration.textTurnMessage(text))
    }

    func sendVideo(_ jpeg: Data) {
        do {
            enqueueMedia(
                try GeminiLiveConfiguration.realtimeVideoMessage(jpeg),
                limit: 32 * 1_024,
                kind: "wideo"
            )
        } catch {
            continuation?.finish(throwing: error)
        }
    }

    func sendToolResponse(id: String, name: String, response: [String: Any]) async throws {
        try await send(GeminiLiveConfiguration.toolResponseMessage(id: id, name: name, response: response))
    }

    func close() async {
        guard !closed else { return }
        closed = true
        ready = false
        clearMediaQueue()
        await closeSocketOnly()
        continuation?.yield(.ended)
        continuation?.finish()
        continuation = nil
        apiKeys = []
        activeAPIKeyIndex = 0
        configuration = nil
        resumptionHandle = nil
    }

    private func openSocket() async throws {
        guard !apiKeys.isEmpty, let configuration else { throw GeminiLiveError.missingAPIKey }
        while activeAPIKeyIndex < apiKeys.count {
            let apiKey = apiKeys[activeAPIKeyIndex]
            var components = URLComponents(url: GeminiLiveConfiguration.endpoint, resolvingAgainstBaseURL: false)!
            components.queryItems = [URLQueryItem(name: "key", value: apiKey)]
            guard let url = components.url else { throw GeminiLiveError.disconnected }

            let task = URLSession.shared.webSocketTask(with: url)
            socket = task
            task.resume()
            do {
                try await send(configuration.setupMessage(resumptionHandle: resumptionHandle))
                receiveTask = Task { [weak self] in
                    await self?.receiveLoop(task: task)
                }
                return
            } catch {
                let wsHandshakeResponse = task.response
                let code = statusCode(for: error, response: wsHandshakeResponse)
                let setupComplete = ready
                let isResuming = resumptionHandle != nil
                let hasNextKey = activeAPIKeyIndex + 1 < apiKeys.count
                let shouldTryNext = GeminiLiveAPIKeyAttemptChain.shouldTryNextKey(
                    statusCode: code,
                    setupComplete: setupComplete,
                    isResuming: isResuming,
                    hasNextKey: hasNextKey
                )
                let allKeysRejected = GeminiLiveAPIKeyAttemptChain.allKeysRejected(
                    statusCode: code,
                    setupComplete: setupComplete,
                    isResuming: isResuming,
                    hasNextKey: hasNextKey
                )
                await closeSocketOnly()
                if shouldTryNext {
                    activeAPIKeyIndex += 1
                    continue
                }
                if allKeysRejected {
                    throw GeminiLiveError.allAPIKeysRejected
                }
                throw error
            }
        }
        throw GeminiLiveError.missingAPIKey
    }

    private func receiveLoop(task: URLSessionWebSocketTask) async {
        do {
            while !Task.isCancelled, task == socket {
                let message = try await task.receive()
                let data: Data
                switch message {
                case let .data(value): data = value
                case let .string(value): data = Data(value.utf8)
                @unknown default: throw GeminiLiveError.invalidResponse
                }
                try await handle(GeminiServerMessage.parse(data))
            }
        } catch is CancellationError {
            return
        } catch {
            await recoverOrFinish(error, response: task.response)
        }
    }

    private func handle(_ message: GeminiServerMessage) async throws {
        if let error = message.serviceError { throw error }
        if let handle = message.resumptionHandle {
            resumptionHandle = handle
            reconnectAttempts = 0
        }
        if message.setupComplete {
            if greetingDispatch.claim(setupComplete: message.setupComplete),
               let initialMessage = try configuration?.initialGreetingMessage() {
                try await send(initialMessage)
            }
            ready = true
            if activeAPIKeyIndex > 0 { continuation?.yield(.apiKeyActivated(activeAPIKeyIndex)) }
            continuation?.yield(.connected)
        }
        if message.interrupted { continuation?.yield(.interrupted) }
        if let text = message.inputTranscript, !text.isEmpty {
            continuation?.yield(.inputTranscript(text))
        }
        if let text = message.outputTranscript, !text.isEmpty {
            continuation?.yield(.outputTranscript(text))
        }
        for chunk in message.audioChunks { continuation?.yield(.audio(chunk)) }
        for call in message.toolCalls { continuation?.yield(.toolRequested(call)) }
        if let modalities = message.inputModalities {
            continuation?.yield(.serverInputModalities(modalities))
        }
        if message.turnComplete { continuation?.yield(.turnComplete) }
        if let delay = message.goAwayDelay, resumptionHandle != nil {
            Task { [weak self] in
                try? await Task.sleep(for: .seconds(delay))
                await self?.resumeSession()
            }
        }
    }

    private func resumeSession() async {
        guard !closed, resumptionHandle != nil else { return }
        continuation?.yield(.reconnecting)
        await closeSocketOnly()
        do {
            try await openSocket()
        } catch {
            await recoverOrFinish(error)
        }
    }

    private func recoverOrFinish(_ error: Error, response: URLResponse? = nil) async {
        guard !closed else { return }
        let shouldTryNextKey = GeminiAPIKeyFailoverPolicy.shouldTryNextKey(
            statusCode: statusCode(for: error, response: response),
            setupComplete: ready,
            isResuming: resumptionHandle != nil,
            hasNextKey: activeAPIKeyIndex + 1 < apiKeys.count
        )
        if shouldTryNextKey {
            activeAPIKeyIndex += 1
            continuation?.yield(.reconnecting)
            await closeSocketOnly()
            do {
                try await openSocket()
                return
            } catch {
                await recoverOrFinish(error)
                return
            }
        }
        if resumptionHandle != nil, reconnectAttempts < 2 {
            reconnectAttempts += 1
            continuation?.yield(.reconnecting)
            if reconnectAttempts > 1 { try? await Task.sleep(for: .seconds(1)) }
            await closeSocketOnly()
            do {
                try await openSocket()
                return
            } catch {
                await recoverOrFinish(error)
                return
            }
        }
        continuation?.finish(throwing: error)
        continuation = nil
        await closeSocketOnly()
    }

    private func statusCode(for error: Error, response: URLResponse?) -> Int? {
        if let liveError = error as? GeminiLiveError {
            if case let .service(code, _, _) = liveError { return code }
            if liveError == .allAPIKeysRejected { return 402 }
        }
        return (response as? HTTPURLResponse)?.statusCode
    }

    private func send(_ data: Data) async throws {
        guard let socket else { throw GeminiLiveError.disconnected }
        guard let text = String(data: data, encoding: .utf8) else { throw GeminiLiveError.invalidResponse }
        try await socket.send(.string(text))
    }

    private func enqueueMedia(_ data: Data, limit: Int, kind: String) {
        guard ready, socket != nil, queuedMediaBytes < limit else {
            if kind == "audio" {
                droppedAudio += 1
                if droppedAudio.isMultiple(of: 25) {
                    continuation?.yield(.mediaDropped(kind, droppedAudio))
                }
            } else {
                droppedVideo += 1
                continuation?.yield(.mediaDropped(kind, droppedVideo))
            }
            return
        }
        mediaQueue.append(QueuedMedia(
            data: data,
            kind: kind,
            enqueuedAt: Date().timeIntervalSince1970
        ))
        queuedMediaBytes += data.count
        let itemCount = mediaQueue.count
        if kind == "audio" { enqueuedAudio += 1 }
        if kind == "audio", enqueuedAudio == 1 || enqueuedAudio.isMultiple(of: 100) {
            continuation?.yield(.mediaMetrics(
                "kolejka: typ=audio dodano=\(enqueuedAudio) elementy=\(itemCount) bajty=\(queuedMediaBytes)"
            ))
        }
        guard !drainingMedia else { return }
        drainingMedia = true
        let generation = mediaGeneration
        Task { [weak self] in await self?.drainMediaQueue(generation: generation) }
    }

    private func drainMediaQueue(generation: Int) async {
        while !closed, ready, generation == mediaGeneration, let item = mediaQueue.first {
            if item.kind == "wideo",
               !GeminiLiveFrameRatePolicy.canPublish(
                lastFrameUptime: lastVideoFrameUptime,
                now: ProcessInfo.processInfo.systemUptime
               ) {
                mediaQueue.removeFirst()
                queuedMediaBytes -= item.data.count
                droppedVideo += 1
                continuation?.yield(.mediaDropped(item.kind, droppedVideo))
                continue
            }
            do {
                try await send(item.data)
            } catch {
                guard generation == mediaGeneration else { return }
                drainingMedia = false
                await recoverOrFinish(error)
                return
            }
            guard generation == mediaGeneration, !mediaQueue.isEmpty else { return }
            mediaQueue.removeFirst()
            queuedMediaBytes -= item.data.count
            let latencyMs = Int((Date().timeIntervalSince1970 - item.enqueuedAt) * 1_000)
            if item.kind == "audio" {
                sentAudio += 1
                if sentAudio == 1 || sentAudio.isMultiple(of: 100) {
                    continuation?.yield(.mediaSent("audio", sentAudio))
                    continuation?.yield(.mediaMetrics(
                        "WebSocket send lokalny: typ=audio liczba=\(sentAudio) opóźnienieMs=\(latencyMs) " +
                        "pozostało=\(mediaQueue.count) bajty=\(queuedMediaBytes)"
                    ))
                }
            } else {
                lastVideoFrameUptime = ProcessInfo.processInfo.systemUptime
                sentVideo += 1
                continuation?.yield(.mediaSent("wideo", sentVideo))
                continuation?.yield(.mediaMetrics(
                    "WebSocket send lokalny: typ=wideo liczba=\(sentVideo) opóźnienieMs=\(latencyMs) " +
                    "pozostało=\(mediaQueue.count) bajty=\(queuedMediaBytes)"
                ))
            }
        }
        if generation == mediaGeneration { drainingMedia = false }
    }

    private func clearMediaQueue() {
        mediaGeneration += 1
        mediaQueue.removeAll(keepingCapacity: true)
        queuedMediaBytes = 0
        drainingMedia = false
    }

    private func closeSocketOnly() async {
        ready = false
        clearMediaQueue()
        receiveTask?.cancel()
        receiveTask = nil
        socket?.cancel(with: .goingAway, reason: nil)
        socket = nil
    }
}
