import Foundation
import Testing

@testable import SpeechSynthesisMCPCore

@Suite("Catalogue")
struct CatalogueTests {

    @Test("Every tool name starts with speech_synthesis_ and is unique")
    func names() {
        let names = ToolCatalog.all().map(\.name)
        #expect(names.allSatisfy { $0.hasPrefix("speech_synthesis_") })
        #expect(Set(names).count == names.count)
        #expect(names.count == 8)
    }

    @Test("Every schema refuses unlisted properties")
    func closedSchemas() {
        for tool in ToolCatalog.all() {
            guard case .object(let schema) = tool.inputSchema else {
                Issue.record("\(tool.name) has no object schema")
                continue
            }
            #expect(schema["additionalProperties"] == .bool(false), "\(tool.name)")
        }
    }

    @Test("Every description is inside the limit")
    func lengths() {
        #expect(ToolStandard.overlongDescriptions(ToolCatalog.all()).isEmpty)
    }

    @Test("Only status and list_voices are read-only")
    func readOnlyHints() {
        let readOnly = ToolCatalog.all().filter { $0.annotations.readOnlyHint == true }.map(\.name)
        #expect(readOnly == [ToolCatalog.statusName, ToolCatalog.listVoicesName])
    }

    @Test("The schemas of speak and write share the utterance properties")
    func utteranceProperties() {
        let speak = Set(ToolCatalog.argumentNames(of: ToolCatalog.speakName))
        let write = Set(ToolCatalog.argumentNames(of: ToolCatalog.writeName))
        #expect(speak.isSubset(of: write))
        #expect(write.subtracting(speak) == ["output_path", "include_markers", "limit", "offset"])
    }

    @Test("The write schema states the longest text and the error names the extensions the code enforces")
    func statedBounds() throws {
        let write = try #require(ToolCatalog.all().first { $0.name == ToolCatalog.writeName })
        let properties = try #require(write.inputSchema.objectValue?["properties"]?.objectValue)
        #expect(properties["text"]?.objectValue?["maxLength"] == .int(ToolCatalog.longestText))
        #expect(properties["ssml"]?.objectValue?["maxLength"] == .int(ToolCatalog.longestText))
        let message = ToolError.unsupportedExtension(given: "mp3", allowed: ToolCatalog.audioFileExtensions).message
        for fileExtension in ToolCatalog.audioFileExtensions {
            #expect(message.contains(".\(fileExtension)"))
        }
    }
}
