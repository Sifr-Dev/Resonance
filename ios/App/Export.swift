import Foundation
import SwiftUI
import UniformTypeIdentifiers
import ResonanceCore

struct ExportDocument: FileDocument {
    static var readableContentTypes: [UTType] {
        [.json, .commaSeparatedText, UTType(filenameExtension: "jsonl") ?? .json]
    }

    var data: Data

    init(data: Data) {
        self.data = data
    }

    init(configuration: ReadConfiguration) throws {
        data = configuration.file.regularFileContents ?? Data()
    }

    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper {
        FileWrapper(regularFileWithContents: data)
    }
}

struct ExportRequest {
    let document: ExportDocument
    let contentType: UTType
    let filename: String
    let count: Int
    let format: ExportFormat
}
