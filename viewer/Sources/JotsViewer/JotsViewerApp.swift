import AppKit
import Foundation
import SwiftUI

private struct IndexEntry: Decodable {
    let path: String
    let title: String?
}

private struct NoteEntry: Identifiable {
    let path: String
    let title: String
    let location: String

    var id: String { path }
}

private struct NoteGroup: Identifiable {
    let id: String
    let name: String
    let notes: [NoteEntry]
}

private enum NoteIndex {
    static func load() throws -> [NoteGroup] {
        let home = FileManager.default.homeDirectoryForCurrentUser.path
        let indexURL = URL(fileURLWithPath: home).appending(path: ".jots/index.json")
        guard FileManager.default.fileExists(atPath: indexURL.path) else { return [] }
        let entries = try JSONDecoder().decode([IndexEntry].self, from: Data(contentsOf: indexURL))
        var groups: [String: [NoteEntry]] = [:]
        var seen: Set<String> = []

        for entry in entries {
            let path = entry.path
            var isDirectory: ObjCBool = false
            guard seen.insert(path).inserted,
                  FileManager.default.fileExists(atPath: path, isDirectory: &isDirectory),
                  !isDirectory.boolValue else {
                continue
            }
            let directory = URL(fileURLWithPath: path).deletingLastPathComponent().path
            let projectPath: String
            if path.hasPrefix(home + "/") {
                let components = path.dropFirst(home.count + 1).split(separator: "/")
                if components.count >= 4, components[0] == "ws" {
                    projectPath = home + "/" + components.prefix(3).joined(separator: "/")
                } else {
                    projectPath = directory
                }
            } else {
                projectPath = directory
            }
            let frontmatterTitle = try? NoteFile.load(path: path).metadata.first(where: { $0.key == "title" })?.value
            let title = [frontmatterTitle, entry.title, URL(fileURLWithPath: path).deletingPathExtension().lastPathComponent]
                .compactMap { $0?.trimmingCharacters(in: .whitespacesAndNewlines) }
                .first(where: { !$0.isEmpty }) ?? path
            let location = directory == projectPath ? "Raíz del proyecto" : String(directory.dropFirst(projectPath.count + 1))
            groups[projectPath, default: []].append(NoteEntry(path: path, title: title, location: location))
        }

        return groups.map { path, notes in
            NoteGroup(
                id: path,
                name: URL(fileURLWithPath: path).lastPathComponent,
                notes: notes.sorted { $0.title.localizedStandardCompare($1.title) == .orderedAscending }
            )
        }
        .sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }
}

private struct MarkdownBlock {
    let id: Int
    let kind: PresentationIntent.Kind
    var text: AttributedString
    let listItemID: Int?
    let marker: String?
    let indentation: Int
    let quoted: Bool
    let tableRowID: Int?
    let tableHeader: Bool
}

private enum MarkdownElement {
    case block(MarkdownBlock)
    case table([[MarkdownBlock]])
}

private enum MarkdownDocument {
    private static let inlineCodeColor = Color(nsColor: NSColor(name: nil) { appearance in
        appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
            ? NSColor(calibratedRed: 0.91, green: 0.72, blue: 0.72, alpha: 1)
            : NSColor(calibratedRed: 0.48, green: 0.24, blue: 0.24, alpha: 1)
    })
    private static let inlineCodeBackground = Color(nsColor: NSColor(name: nil) { appearance in
        NSColor(calibratedWhite: appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua ? 1 : 0, alpha: 0.05)
    })

    static func parse(_ source: String, baseURL: URL) throws -> [MarkdownElement] {
        let parsed = try AttributedString(markdown: source, options: .init(interpretedSyntax: .full), baseURL: baseURL)
        var blocks: [MarkdownBlock] = []

        for run in parsed.runs {
            guard let components = run.presentationIntent?.components, let leaf = components.first else { continue }
            var text = AttributedString(parsed[run.range])
            if run.inlinePresentationIntent?.contains(.code) == true {
                text.foregroundColor = inlineCodeColor
                text.backgroundColor = inlineCodeBackground
            }
            if blocks.last?.id == leaf.identity {
                blocks[blocks.count - 1].text.append(text)
                continue
            }

            let listItem = components.first { component in
                if case .listItem = component.kind { return true }
                return false
            }
            let ordered = components.contains { $0.kind == .orderedList }
            let indentation = components.filter { $0.kind == .orderedList || $0.kind == .unorderedList }.count
            var marker: String?
            if let listItem, blocks.last?.listItemID != listItem.identity {
                if case .listItem(let ordinal) = listItem.kind {
                    marker = ordered ? "\(ordinal)." : "•"
                }
            }
            let row = components.first { component in
                if case .tableRow = component.kind { return true }
                return component.kind == .tableHeaderRow
            }
            blocks.append(MarkdownBlock(
                id: leaf.identity,
                kind: leaf.kind,
                text: text,
                listItemID: listItem?.identity,
                marker: marker,
                indentation: indentation,
                quoted: components.contains { $0.kind == .blockQuote },
                tableRowID: row?.identity,
                tableHeader: components.contains { $0.kind == .tableHeaderRow }
            ))
        }

        var elements: [MarkdownElement] = []
        var rows: [[MarkdownBlock]] = []
        var rowID: Int?
        for block in blocks {
            if let tableRowID = block.tableRowID {
                if rowID != tableRowID {
                    rows.append([])
                    rowID = tableRowID
                }
                rows[rows.count - 1].append(block)
            } else {
                if !rows.isEmpty {
                    elements.append(.table(rows))
                    rows = []
                    rowID = nil
                }
                elements.append(.block(block))
            }
        }
        if !rows.isEmpty { elements.append(.table(rows)) }
        return elements
    }
}

private struct MarkdownContent: View {
    let elements: [MarkdownElement]

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            ForEach(elements.indices, id: \.self) { index in
                switch elements[index] {
                case .block(let block):
                    blockView(block)
                case .table(let rows):
                    VStack(spacing: 0) {
                        ForEach(rows.indices, id: \.self) { row in
                            HStack(alignment: .top, spacing: 0) {
                                ForEach(rows[row].indices, id: \.self) { column in
                                    Text(rows[row][column].text)
                                        .fontWeight(rows[row][column].tableHeader ? .semibold : .regular)
                                        .fixedSize(horizontal: false, vertical: true)
                                        .frame(maxWidth: .infinity, alignment: .topLeading)
                                        .padding(8)
                                    if column < rows[row].count - 1 {
                                        Divider()
                                    }
                                }
                            }
                            .border(.separator)
                        }
                    }
                }
            }
        }
        .textSelection(.enabled)
    }

    @ViewBuilder
    private func blockView(_ block: MarkdownBlock) -> some View {
        switch block.kind {
        case .header(let level):
            Text(block.text)
                .font(headingFont(level))
                .frame(maxWidth: .infinity, alignment: .leading)
        case .codeBlock:
            Text(block.text)
                .font(.system(.body, design: .monospaced))
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(12)
                .background(.quaternary, in: RoundedRectangle(cornerRadius: 8))
        case .thematicBreak:
            Divider()
        default:
            HStack(alignment: .top, spacing: 8) {
                if block.listItemID != nil {
                    Text(block.marker ?? "")
                        .frame(width: 24, alignment: .trailing)
                }
                Text(block.text)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding(.leading, CGFloat(max(0, block.indentation - 1) * 20 + (block.quoted ? 12 : 0)))
            .overlay(alignment: .leading) {
                if block.quoted {
                    Rectangle().fill(.secondary).frame(width: 3)
                }
            }
        }
    }

    private func headingFont(_ level: Int) -> Font {
        switch level {
        case 1: .largeTitle.bold()
        case 2: .title.bold()
        case 3: .title2.bold()
        case 4: .title3.bold()
        default: .headline
        }
    }
}

private struct MetadataField: Decodable, Identifiable {
    let key: String
    let value: String

    var id: String { key }
}

private enum FrontmatterError: LocalizedError {
    case unclosed
    case invalid(String)

    var errorDescription: String? {
        switch self {
        case .unclosed: "El frontmatter YAML no tiene cierre."
        case .invalid(let message): "No se pudo leer el frontmatter YAML: \(message)"
        }
    }
}

private enum FrontmatterParser {
    static func parse(_ yaml: String) throws -> [MetadataField] {
        let lines = yaml.components(separatedBy: "\n")
        var fields: [MetadataField] = []
        var index = 0

        while index < lines.count {
            let line = lines[index].trimmingCharacters(in: .whitespacesAndNewlines)
            index += 1
            if line.isEmpty || line.hasPrefix("#") { continue }
            guard lines[index - 1].first?.isWhitespace != true,
                  let colon = line.firstIndex(of: ":") else {
                throw FrontmatterError.invalid("línea \(index): se esperaba una clave y un valor")
            }
            let key = String(line[..<colon]).trimmingCharacters(in: .whitespaces)
            guard !key.isEmpty else {
                throw FrontmatterError.invalid("línea \(index): la clave está vacía")
            }
            guard !fields.contains(where: { $0.key == key }) else {
                throw FrontmatterError.invalid("línea \(index): la clave \(key) está duplicada")
            }
            let raw = String(line[line.index(after: colon)...]).trimmingCharacters(in: .whitespaces)
            let value: String

            if raw == "|" || raw == ">" {
                var parts: [String] = []
                while index < lines.count && (lines[index].hasPrefix("  ") || lines[index].isEmpty) {
                    parts.append(lines[index].hasPrefix("  ") ? String(lines[index].dropFirst(2)) : "")
                    index += 1
                }
                if raw == "|" {
                    value = parts.joined(separator: "\n")
                } else {
                    var folded = ""
                    for position in parts.indices {
                        if position > 0 {
                            folded += parts[position].isEmpty || parts[position - 1].isEmpty ? "\n" : " "
                        }
                        folded += parts[position]
                    }
                    value = folded
                }
            } else if raw.isEmpty, index < lines.count, lines[index].hasPrefix("  - ") {
                var parts: [String] = []
                while index < lines.count, lines[index].hasPrefix("  - ") {
                    parts.append(try scalar(String(lines[index].dropFirst(4)), line: index + 1))
                    index += 1
                }
                value = parts.joined(separator: "\n")
            } else {
                value = try scalar(raw, line: index)
            }
            fields.append(MetadataField(key: key, value: value))
        }
        return fields
    }

    private static func scalar(_ raw: String, line: Int) throws -> String {
        let value = raw.trimmingCharacters(in: .whitespaces)
        if value.hasPrefix("\"") {
            guard let data = value.data(using: .utf8),
                  let decoded = try? JSONDecoder().decode(String.self, from: data) else {
                throw FrontmatterError.invalid("línea \(line): cadena entre comillas inválida")
            }
            return decoded
        }
        if value.hasPrefix("'") {
            guard value.count >= 2, value.hasSuffix("'") else {
                throw FrontmatterError.invalid("línea \(line): cadena entre comillas inválida")
            }
            return String(value.dropFirst().dropLast()).replacingOccurrences(of: "''", with: "'")
        }
        if value.hasPrefix("[") || value.hasPrefix("{") || value.hasPrefix("!") || value.hasPrefix("&") || value.hasPrefix("*") {
            throw FrontmatterError.invalid("línea \(line): estructura YAML no soportada")
        }
        if let comment = value.firstIndex(of: "#"), comment > value.startIndex,
           value[value.index(before: comment)].isWhitespace {
            return value[..<comment].trimmingCharacters(in: .whitespaces)
        }
        return value
    }
}

private enum NoteFile {
    static func load(path: String) throws -> (body: String, metadata: [MetadataField]) {
        let source = try String(contentsOfFile: path, encoding: .utf8)
        let lines = source.components(separatedBy: "\n")
        guard lines.first?.trimmingCharacters(in: .whitespacesAndNewlines) == "---" else {
            return (source, [])
        }
        guard let end = lines.dropFirst().firstIndex(where: {
            let line = $0.trimmingCharacters(in: .whitespacesAndNewlines)
            return line == "---" || line == "..."
        }) else {
            throw FrontmatterError.unclosed
        }

        let yaml = lines[1..<end].joined(separator: "\n")
        let body = lines.dropFirst(end + 1).joined(separator: "\n")
        return (body, try FrontmatterParser.parse(yaml))
    }
}

private struct NoteDetail: View {
    let path: String
    let title: String
    @State private var content: [MarkdownElement]?
    @State private var metadata: [MetadataField] = []
    @State private var errorMessage: String?
    @State private var showsMetadata = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                Text(title)
                    .font(.title2.bold())
                if let content {
                    MarkdownContent(elements: content)
                } else if let errorMessage {
                    Text(errorMessage).foregroundStyle(.secondary)
                }
            }
            .frame(maxWidth: 800, alignment: .leading)
            .frame(maxWidth: .infinity, alignment: .center)
            .padding(32)
        }
        .toolbar {
            Button("Metadatos", systemImage: "sidebar.right") { showsMetadata.toggle() }
                .disabled(metadata.isEmpty)
        }
        .inspector(isPresented: $showsMetadata) {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    ForEach(metadata) { field in
                        VStack(alignment: .leading, spacing: 4) {
                            Text(field.key)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                            Text(field.value)
                                .textSelection(.enabled)
                        }
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding()
            }
            .inspectorColumnWidth(min: 220, ideal: 300)
        }
        .task(id: path) {
            do {
                let note = try NoteFile.load(path: path)
                content = try MarkdownDocument.parse(note.body, baseURL: URL(fileURLWithPath: path).deletingLastPathComponent())
                metadata = note.metadata
                if metadata.isEmpty { showsMetadata = false }
                errorMessage = nil
            } catch {
                content = nil
                metadata = []
                showsMetadata = false
                errorMessage = error.localizedDescription
            }
        }
    }
}

private struct ContentView: View {
    @State private var groups: [NoteGroup] = []
    @State private var collapsedProjects: Set<String> = []
    @State private var selection: String?
    @State private var errorMessage: String?

    var body: some View {
        NavigationSplitView {
            List(selection: $selection) {
                ForEach(groups) { group in
                    Section(isExpanded: Binding(
                        get: { !collapsedProjects.contains(group.id) },
                        set: { expanded in
                            if expanded {
                                collapsedProjects.remove(group.id)
                            } else {
                                collapsedProjects.insert(group.id)
                            }
                        }
                    )) {
                        ForEach(group.notes) { note in
                            VStack(alignment: .leading, spacing: 3) {
                                Text(note.title)
                                    .lineLimit(2)
                                Text(note.location)
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                    .lineLimit(1)
                                    .truncationMode(.middle)
                            }
                            .tag(note.path)
                            .help(note.path)
                        }
                    } header: {
                        Text(group.name)
                    }
                }
            }
            .listStyle(.sidebar)
            .navigationTitle("Jots")
            .toolbar {
                Button("Recargar", systemImage: "arrow.clockwise", action: reload)
            }
            .frame(minWidth: 280)
        } detail: {
            if let selection, let note = groups.flatMap(\.notes).first(where: { $0.path == selection }) {
                NoteDetail(path: note.path, title: note.title)
            } else if let errorMessage {
                ContentUnavailableView("No se pudo leer el índice", systemImage: "exclamationmark.triangle", description: Text(errorMessage))
            } else if groups.isEmpty {
                ContentUnavailableView("No hay notas indexadas", systemImage: "note.text", description: Text("Las notas añadidas con jots aparecerán aquí."))
            } else {
                ContentUnavailableView("Selecciona una nota", systemImage: "note.text")
            }
        }
        .frame(minWidth: 760, minHeight: 500)
        .onAppear(perform: reload)
    }

    private func reload() {
        do {
            groups = try NoteIndex.load()
            errorMessage = nil
        } catch {
            groups = []
            errorMessage = error.localizedDescription
        }
    }
}

@main
struct JotsViewerApp: App {
    var body: some Scene {
        WindowGroup("Jots") {
            ContentView()
        }
    }
}
