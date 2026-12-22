import XCTest
#if canImport(ProactiviewMeta)
@testable import ProactiviewMeta
#elseif canImport(Proactiview)
@testable import Proactiview
#endif

final class PortableArchiveTests: XCTestCase {
    private func validPortableSettings(apiKey: String? = nil) -> PortableSettings {
        PortableSettings(
            apiKey: apiKey,
            voice: "Kore",
            language: "pl",
            windowsCameraId: "",
            echoProtection: true,
            prompts: ["pl": "Pomagaj zwięźle."]
        )
    }

    func testImportujeFormatProactiviewWersjaPierwsza() throws {
        let json = #"""
        {
          "format": "Proactiview",
          "version": 1,
          "settings": {
            "apiKey": "testowy-klucz",
            "voice": "Kore",
            "language": "pl",
            "windowsCameraId": "",
            "echoProtection": true,
            "prompts": {"pl": "Pomagaj zwięźle."}
          },
          "conversations": [{
            "id": "1BB447ED-1D39-4B8F-A708-B018FF9A7F87",
            "updatedAt": 1796515200000,
            "name": "Próba",
            "favorite": true,
            "transcript": [
              {"gemini": false, "text": "Co widzisz?"},
              {"gemini": true, "text": "Widzę drzwi."}
            ]
          }]
        }
        """#

        let archive = try JSONDecoder().decode(PortableArchive.self, from: Data(json.utf8))
        try archive.validate()

        XCTAssertEqual(archive.conversations.count, 1)
        XCTAssertEqual(archive.conversations[0].transcript.count, 2)
        XCTAssertEqual(archive.settings.language, "pl")
    }

    func testEksportArchiwumZachowujeOpcjonalneUstawieniaNazewnictwaZdjec() throws {
        let settings = PortableSettings(
            voice: "Kore",
            language: "pl",
            windowsCameraId: "",
            echoProtection: true,
            prompts: ["pl": "Pomagaj zwięźle."],
            friendlyCaptureNames: false,
            captureNameDateTime: true
        )
        let archive = PortableArchive(
            format: "Proactiview",
            version: 1,
            settings: settings,
            conversations: []
        )

        let encoded = try JSONEncoder().encode(archive)
        let decoded = try JSONDecoder().decode(PortableArchive.self, from: encoded)

        XCTAssertEqual(decoded.settings.friendlyCaptureNames, false)
        XCTAssertEqual(decoded.settings.captureNameDateTime, true)
        try decoded.validate()

        let crossPlatformJSON = String(decoding: encoded, as: UTF8.self)
        XCTAssertTrue(crossPlatformJSON.contains("\"friendlyCaptureNames\":false"))
        XCTAssertTrue(crossPlatformJSON.contains("\"captureNameDateTime\":true"))
        XCTAssertTrue(crossPlatformJSON.contains("\"windowsCameraId\":\"\""))
    }

    func testOdrzucaNieznanaWersje() throws {
        let archive = PortableArchive(
            format: "Proactiview",
            version: 2,
            settings: validPortableSettings(),
            conversations: []
        )
        XCTAssertThrowsError(try archive.validate()) { error in
            XCTAssertEqual(error as? ArchiveError, .unsupportedVersion(2))
        }
    }

    func testImportArchiwumOdrzucaDanePowyzejLimituAndroida() async throws {
        let store = ConversationStore(fileURL: FileManager.default.temporaryDirectory
            .appendingPathComponent("proactiview-oversized-\(UUID().uuidString).json"))
        let data = Data(repeating: 0x20, count: 32 * 1024 * 1024 + 1)

        do {
            _ = try await store.importArchive(data)
            XCTFail("Import powinien odrzucić plik większy niż limit Androida.")
        } catch let error as ArchiveError {
            XCTAssertEqual(error, .archiveTooLarge)
        }
    }

    func testImportArchiwumOdrzucaNieprawidlowyKluczApi() throws {
        let archive = PortableArchive(
            format: "Proactiview",
            version: 1,
            settings: validPortableSettings(apiKey: "bad key"),
            conversations: []
        )

        XCTAssertThrowsError(try archive.validate())
    }

    func testSharedCPolicyAcceptsEveryPortableLanguage() throws {
        let supportedLanguages = ["ar", "bn", "de", "en", "es", "fr", "hi", "id", "ja", "pl", "pt", "ru", "ur", "zh-Hans"]
        for language in supportedLanguages {
            let archive = PortableArchive(
                format: "Proactiview",
                version: 1,
                settings: PortableSettings(
                    voice: "Kore",
                    language: language,
                    windowsCameraId: "",
                    echoProtection: true,
                    prompts: [language: "Shared policy test"]
                ),
                conversations: []
            )
            XCTAssertNoThrow(try archive.validate(), "Language: \(language)")
        }
    }

    func testSharedCPolicyRejectsUnsupportedLanguageAndPromptKeys() throws {
        let invalidLanguage = PortableArchive(
            format: "Proactiview",
            version: 1,
            settings: PortableSettings(
                voice: "Kore",
                language: "pt-BR",
                windowsCameraId: "",
                echoProtection: true,
                prompts: ["pl": "Prompt"]
            ),
            conversations: []
        )
        XCTAssertThrowsError(try invalidLanguage.validate()) { error in
            XCTAssertEqual(error as? ArchiveError, .invalidSettings)
        }

        let invalidPromptLanguage = PortableArchive(
            format: "Proactiview",
            version: 1,
            settings: PortableSettings(
                voice: "Kore",
                language: "en",
                windowsCameraId: "",
                echoProtection: true,
                prompts: ["pt-BR": "Prompt"]
            ),
            conversations: []
        )
        XCTAssertThrowsError(try invalidPromptLanguage.validate()) { error in
            XCTAssertEqual(error as? ArchiveError, .invalidSettings)
        }
    }

    func testSharedCPolicyValidatesVoiceIdentifierUTF16Boundaries() throws {
        let validVoice = PortableArchive(
            format: "Proactiview",
            version: 1,
            settings: PortableSettings(
                voice: String(repeating: "😀", count: 128),
                language: "en",
                windowsCameraId: "",
                echoProtection: true,
                prompts: ["en": "Prompt"]
            ),
            conversations: []
        )
        XCTAssertNoThrow(try validVoice.validate())

        let tooLongVoice = PortableArchive(
            format: "Proactiview",
            version: 1,
            settings: PortableSettings(
                voice: String(repeating: "😀", count: 129),
                language: "en",
                windowsCameraId: "",
                echoProtection: true,
                prompts: ["en": "Prompt"]
            ),
            conversations: []
        )
        XCTAssertThrowsError(try tooLongVoice.validate()) { error in
            XCTAssertEqual(error as? ArchiveError, .invalidSettings)
        }

        let controlCharacterVoice = PortableArchive(
            format: "Proactiview",
            version: 1,
            settings: PortableSettings(
                voice: "Kore\n",
                language: "en",
                windowsCameraId: "",
                echoProtection: true,
                prompts: ["en": "Prompt"]
            ),
            conversations: []
        )
        XCTAssertThrowsError(try controlCharacterVoice.validate()) { error in
            XCTAssertEqual(error as? ArchiveError, .invalidSettings)
        }
    }

    func testImportArchiwumOdrzucaPowtorzoneIdRozmow() throws {
        let id = UUID(uuidString: "1BB447ED-1D39-4B8F-A708-B018FF9A7F87")!
        let archive = PortableArchive(
            format: "Proactiview",
            version: 1,
            settings: validPortableSettings(),
            conversations: [
                Conversation(id: id, name: "Pierwsza"),
                Conversation(id: id, name: "Druga")
            ]
        )

        XCTAssertThrowsError(try archive.validate()) { error in
            XCTAssertEqual(error as? ArchiveError, .duplicateConversationID)
        }
    }

    func testImportArchiwumOdrzucaZeroweIdRozmowy() throws {
        let archive = PortableArchive(
            format: "Proactiview",
            version: 1,
            settings: validPortableSettings(),
            conversations: [Conversation(
                id: UUID(uuidString: "00000000-0000-0000-0000-000000000000")!,
                name: "Zerowy identyfikator"
            )]
        )

        XCTAssertThrowsError(try archive.validate()) { error in
            XCTAssertEqual(error as? ArchiveError, .invalidConversationID)
        }
    }

    func testImportArchiwumOdrzucaDateRozmowyPozaZakresem() throws {
        let archive = PortableArchive(
            format: "Proactiview",
            version: 1,
            settings: validPortableSettings(),
            conversations: [Conversation(
                id: UUID(uuidString: "1BB447ED-1D39-4B8F-A708-B018FF9A7F87")!,
                updatedAt: 253_402_300_800_000,
                name: "Poza zakresem"
            )]
        )

        XCTAssertThrowsError(try archive.validate()) { error in
            XCTAssertEqual(error as? ArchiveError, .invalidConversationDate)
        }
    }

    func testImportArchiwumAkceptujeDatyNaGranicachZakresuAndroida() throws {
        let archive = PortableArchive(
            format: "Proactiview",
            version: 1,
            settings: validPortableSettings(),
            conversations: [
                Conversation(
                    id: UUID(uuidString: "1BB447ED-1D39-4B8F-A708-B018FF9A7F87")!,
                    updatedAt: -62_135_596_800_000,
                    name: "Granica dolna"
                ),
                Conversation(
                    id: UUID(uuidString: "2CC558FE-2E40-4C19-B819-C12900AB8F98")!,
                    updatedAt: 253_402_300_799_999,
                    name: "Granica górna"
                )
            ]
        )

        XCTAssertNoThrow(try archive.validate())
    }

    func testImportArchiwumZachowujeIstniejaceRozmowyIImportujeNowe() async throws {
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("proactiview-archive-\(UUID().uuidString).json")
        defer { try? FileManager.default.removeItem(at: url) }
        let store = ConversationStore(fileURL: url)
        let existingID = UUID(uuidString: "1BB447ED-1D39-4B8F-A708-B018FF9A7F87")!
        let importedID = UUID(uuidString: "2CC558FE-2E40-4C19-B819-C12900AB8F98")!
        let existing = Conversation(id: existingID, name: "Lokalna")
        try await store.save([existing])

        let result = try await store.mergeImported([
            Conversation(id: existingID, name: "Z kopii"),
            Conversation(id: importedID, name: "Nowa z kopii")
        ])

        XCTAssertEqual(result.map(\.id), [existingID, importedID])
        XCTAssertEqual(result.first(where: { $0.id == existingID })?.name, "Lokalna")
        let persisted = try await store.load()
        XCTAssertEqual(persisted.map(\.id), [existingID, importedID])
    }

    func testStanPolaczeniaMaNazweDlaVoiceOver() {
        XCTAssertEqual(CallState.connected.accessibilityDescription, L("call.state_connected"))
        XCTAssertTrue(CallState.failed("brak sieci").accessibilityDescription.contains("brak sieci"))
    }

    func testKonfiguracjaGeminiDeklarujeTylkoDostepneFunkcje() throws {
        let configuration = GeminiLiveConfiguration(
            instruction: "Opisuj otoczenie.",
            voiceName: "Kore",
            history: []
        )
        let root = try XCTUnwrap(
            JSONSerialization.jsonObject(with: configuration.setupMessage()) as? [String: Any]
        )
        let setup = try XCTUnwrap(root["setup"] as? [String: Any])
        let proactivity = try XCTUnwrap(setup["proactivity"] as? [String: Any])
        let generation = try XCTUnwrap(setup["generationConfig"] as? [String: Any])

        XCTAssertEqual(setup["model"] as? String, "models/gemini-4-live")
        XCTAssertEqual(proactivity["proactiveAudio"] as? Bool, true)
        XCTAssertEqual(proactivity["proactiveVideo"] as? Bool, false)
        let tools = try XCTUnwrap(setup["tools"] as? [[String: Any]])
        let declarations = try XCTUnwrap(tools.first?["functionDeclarations"] as? [[String: Any]])
        XCTAssertEqual(declarations.compactMap { $0["name"] as? String }, ["end_call"])
        XCTAssertEqual(generation["responseModalities"] as? [String], ["AUDIO"])

        let cameraConfiguration = GeminiLiveConfiguration(
            instruction: "Opisuj otoczenie.",
            voiceName: "Kore",
            history: [],
            videoEnabled: true,
            lightControlEnabled: true
        )
        let cameraRoot = try XCTUnwrap(
            JSONSerialization.jsonObject(with: cameraConfiguration.setupMessage()) as? [String: Any]
        )
        let cameraSetup = try XCTUnwrap(cameraRoot["setup"] as? [String: Any])
        let cameraProactivity = try XCTUnwrap(cameraSetup["proactivity"] as? [String: Any])
        XCTAssertEqual(cameraProactivity["proactiveVideo"] as? Bool, true)
        let cameraTools = try XCTUnwrap(cameraSetup["tools"] as? [[String: Any]])
        let cameraDeclarations = try XCTUnwrap(
            cameraTools.first?["functionDeclarations"] as? [[String: Any]]
        )
        XCTAssertEqual(
            cameraDeclarations.compactMap { $0["name"] as? String },
            ["set_device_light", "end_call"]
        )

        let photoConfiguration = GeminiLiveConfiguration(
            instruction: "Opisuj otoczenie.",
            voiceName: "Kore",
            history: [],
            videoEnabled: true,
            photoCaptureAvailable: true
        )
        let photoRoot = try XCTUnwrap(
            JSONSerialization.jsonObject(with: photoConfiguration.setupMessage()) as? [String: Any]
        )
        let photoSetup = try XCTUnwrap(photoRoot["setup"] as? [String: Any])
        let photoTools = try XCTUnwrap(photoSetup["tools"] as? [[String: Any]])
        let photoDeclarations = try XCTUnwrap(
            photoTools.first?["functionDeclarations"] as? [[String: Any]]
        )
        XCTAssertEqual(
            photoDeclarations.compactMap { $0["name"] as? String },
            ["end_call", "take_photo"]
        )
    }

    func testPustaInstrukcjaPomijaCalePoleSystemInstruction() throws {
        let configuration = GeminiLiveConfiguration(
            instruction: "",
            voiceName: "",
            history: [],
            videoEnabled: true,
            lightControlEnabled: true,
            screenSharingAvailable: true,
            photoCaptureAvailable: true
        )
        let root = try XCTUnwrap(
            JSONSerialization.jsonObject(with: configuration.setupMessage()) as? [String: Any]
        )
        let setup = try XCTUnwrap(root["setup"] as? [String: Any])

        XCTAssertNil(setup["systemInstruction"])
    }

    func testInteraktywnaRozmowaZachowujeObslugeWideoPrzedStartemKamery() throws {
        XCTAssertTrue(GeminiLiveConfiguration.interactiveCallSupportsVideo)

        let configuration = GeminiLiveConfiguration(
            instruction: "Opisuj otoczenie.",
            voiceName: "Kore",
            history: [],
            videoEnabled: GeminiLiveConfiguration.interactiveCallSupportsVideo
        )
        let root = try XCTUnwrap(
            JSONSerialization.jsonObject(with: configuration.setupMessage()) as? [String: Any]
        )
        let setup = try XCTUnwrap(root["setup"] as? [String: Any])
        let proactivity = try XCTUnwrap(setup["proactivity"] as? [String: Any])
        let input = try XCTUnwrap(setup["realtimeInputConfig"] as? [String: Any])

        XCTAssertEqual(proactivity["proactiveVideo"] as? Bool, true)
        XCTAssertEqual(input["turnCoverage"] as? String, "TURN_INCLUDES_AUDIO_ACTIVITY_AND_ALL_VIDEO")
    }

    func testParserOdczytujeModalnosciWejsciaZWykorzystaniaSerwera() throws {
        let json: [String: Any] = [
            "usageMetadata": [
                "promptTokensDetails": [
                    ["modality": "VIDEO", "tokenCount": 24],
                    ["modality": "AUDIO", "tokenCount": 8],
                    ["modality": "IMAGE", "tokenCount": 128],
                    ["modality": "MODALITY_UNSPECIFIED", "tokenCount": 0],
                    ["modality": "UNKNOWN", "tokenCount": 1]
                ]
            ]
        ]

        let parsed = try GeminiServerMessage.parse(JSONSerialization.data(withJSONObject: json))

        XCTAssertEqual(parsed.inputModalities, Optional(["AUDIO", "IMAGE", "VIDEO"]))
    }

    func testParserOdczytujeTranskrypcjeAudioIWznowienie() throws {
        let audio = Data([1, 2, 3, 4])
        let json: [String: Any] = [
            "sessionResumptionUpdate": ["resumable": true, "newHandle": "uchwyt"],
            "serverContent": [
                "inputTranscription": ["text": "Pytanie"],
                "outputTranscription": ["text": "Odpowiedź"],
                "modelTurn": ["parts": [[
                    "inlineData": ["mimeType": "audio/pcm;rate=24000", "data": audio.base64EncodedString()]
                ]]],
                "turnComplete": true
            ]
        ]
        let parsed = try GeminiServerMessage.parse(JSONSerialization.data(withJSONObject: json))

        XCTAssertEqual(parsed.resumptionHandle, "uchwyt")
        XCTAssertEqual(parsed.inputTranscript, "Pytanie")
        XCTAssertEqual(parsed.outputTranscript, "Odpowiedź")
        XCTAssertEqual(parsed.audioChunks, [audio])
        XCTAssertNil(parsed.inputModalities)
        XCTAssertTrue(parsed.turnComplete)
    }

    func testHistoriaJestOgraniczonaBezUszkadzaniaZnakow() {
        let longText = String(repeating: "ą", count: GeminiLiveConfiguration.historyCharacterLimit + 10)
        let configuration = GeminiLiveConfiguration(
            instruction: "",
            voiceName: "",
            history: [TranscriptEntry(gemini: false, text: longText)]
        )
        let turns = configuration.recentTurns()
        let parts = turns.first?["parts"] as? [[String: String]]

        XCTAssertEqual(parts?.first?["text"]?.count, GeminiLiveConfiguration.historyCharacterLimit)
    }

    func testFormatyAudioSaZgodneZGeminiLive() {
        XCTAssertEqual(LiveAudioEngine.inputSampleRate, 16_000)
        XCTAssertEqual(LiveAudioEngine.outputSampleRate, 24_000)
    }
}
