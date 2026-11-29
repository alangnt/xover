// xover's games window: add, remove and play the games in your games file.
//
// Built and opened by `xover gui`. Everything goes through the xover script (whose path the
// build writes into the app's Resources/xover-path), so the GUI never edits the games file itself.
// To run it without building the app: XOVER_SCRIPT=/path/to/xover swift -parse-as-library gui/XoverGUI.swift

import AppKit
import SwiftUI

// MARK: - Talking to xover

struct Game: Identifiable {
    let id: String  // short name, as in `xover play <id>`
    let bottle: String
    let appID: String
    let renderer: String
    let name: String
    let artPath: String  // Steam box art, empty until Steam has cached it
}

/// The graphics renderers a game can use, as `xover set-renderer` names them.
enum Renderer {
    static let all: [(id: String, label: String)] = [
        ("d3dmetal", "D3DMetal (default)"),
        ("dxvk", "DXVK"),
        ("wined3d", "WineD3D"),
    ]
}

enum Xover {
    static let scriptPath: String = {
        if let path = ProcessInfo.processInfo.environment["XOVER_SCRIPT"] { return path }
        if let url = Bundle.main.url(forResource: "xover-path", withExtension: nil),
           let path = try? String(contentsOf: url, encoding: .utf8) {
            return path.trimmingCharacters(in: .whitespacesAndNewlines)
        }
        return "/usr/local/bin/xover"
    }()

    struct Failure: LocalizedError {
        let message: String
        var errorDescription: String? { message }
    }

    /// Runs `xover <args>` off the main thread and returns its output.
    /// On failure, throws xover's own error message ("xover: ..." lines).
    @discardableResult
    static func run(_ args: [String]) async throws -> String {
        try await Task.detached(priority: .userInitiated) {
            let process = Process()
            process.executableURL = URL(fileURLWithPath: scriptPath)
            process.arguments = args
            let pipe = Pipe()
            process.standardOutput = pipe
            process.standardError = pipe
            process.standardInput = FileHandle.nullDevice
            try process.run()
            let data = pipe.fileHandleForReading.readDataToEndOfFile()
            process.waitUntilExit()
            let output = String(decoding: data, as: UTF8.self)
            guard process.terminationStatus == 0 else {
                let errors = output.split(separator: "\n").filter { $0.hasPrefix("xover: ") }
                let message = errors.last.map { String($0.dropFirst("xover: ".count)) }
                    ?? output.trimmingCharacters(in: .whitespacesAndNewlines)
                throw Failure(message: message.isEmpty ? "xover exited with status \(process.terminationStatus)" : message)
            }
            return output
        }.value
    }
}

@MainActor
final class Library: ObservableObject {
    @Published private(set) var games: [Game] = []
    @Published private(set) var launching: Set<String> = []
    @Published var error: String?

    func reload() async {
        do {
            let output = try await Xover.run(["__games"])
            games = output.split(separator: "\n").compactMap { line in
                let f = line.split(separator: "\t", omittingEmptySubsequences: false).map(String.init)
                guard f.count == 6 else { return nil }
                return Game(id: f[0], bottle: f[1], appID: f[2], renderer: f[3], name: f[4], artPath: f[5])
            }
        } catch {
            self.error = error.localizedDescription
        }
    }

    func add(name: String, appID: String) async -> Bool { await perform(["add", appID, name]) }

    func remove(_ game: Game) async { await perform(["remove", game.id]) }

    func setRenderer(_ renderer: String, for game: Game) async {
        guard renderer != game.renderer else { return }
        await perform(["set-renderer", game.id, renderer])
    }

    func play(_ game: Game) async {
        launching.insert(game.id)
        do {
            try await Xover.run(["play", game.id])
            // xover returns as soon as Steam is started; keep the spinner up while the game opens.
            try? await Task.sleep(nanoseconds: 4_000_000_000)
        } catch {
            self.error = error.localizedDescription
        }
        launching.remove(game.id)
    }

    func openSteam() async {
        do { try await Xover.run(["steam"]) } catch { self.error = error.localizedDescription }
    }

    @discardableResult
    private func perform(_ args: [String]) async -> Bool {
        do {
            try await Xover.run(args)
            await reload()
            return true
        } catch {
            self.error = error.localizedDescription
            return false
        }
    }
}

// MARK: - Views

@main
struct XoverApp: App {
    @NSApplicationDelegateAdaptor private var delegate: AppDelegate
    @StateObject private var library = Library()

    var body: some Scene {
        Window("xover", id: "main") {
            ContentView().environmentObject(library)
        }
        .defaultSize(width: 540, height: 600)
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }
}

struct ContentView: View {
    @EnvironmentObject private var library: Library
    @State private var gameToRemove: Game?

    var body: some View {
        VStack(spacing: 0) {
            if library.games.isEmpty {
                VStack(spacing: 8) {
                    Image(systemName: "gamecontroller")
                        .font(.system(size: 40))
                        .foregroundStyle(.secondary)
                    Text("No games yet").font(.title3)
                    Text("Add one below with its name and Steam ID.").foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                List(library.games) { game in
                    GameRow(
                        game: game,
                        launching: library.launching.contains(game.id),
                        play: { Task { await library.play(game) } },
                        setRenderer: { renderer in Task { await library.setRenderer(renderer, for: game) } },
                        remove: { gameToRemove = game }
                    )
                }
            }
            Divider()
            AddGameForm()
        }
        .frame(minWidth: 460, minHeight: 360)
        .toolbar {
            ToolbarItemGroup {
                Button { Task { await library.openSteam() } } label: {
                    Label("Open Steam", systemImage: "arrow.up.forward.app")
                        .labelStyle(.titleAndIcon)
                }
                .help("Open Steam to install, update or manage games")
                Button { Task { await library.reload() } } label: {
                    Label("Reload", systemImage: "arrow.clockwise")
                }
                .help("Reload the games file")
            }
        }
        .task { await library.reload() }
        .confirmationDialog(
            "Remove \(gameToRemove?.name ?? "this game")?",
            isPresented: Binding(get: { gameToRemove != nil }, set: { if !$0 { gameToRemove = nil } }),
            presenting: gameToRemove
        ) { game in
            Button("Remove", role: .destructive) { Task { await library.remove(game) } }
        } message: { _ in
            Text("It only leaves this list. The game stays installed in Steam.")
        }
        .alert(
            "Something went wrong",
            isPresented: Binding(get: { library.error != nil }, set: { if !$0 { library.error = nil } })
        ) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(library.error ?? "")
        }
    }
}

struct GameRow: View {
    let game: Game
    let launching: Bool
    let play: () -> Void
    let setRenderer: (String) -> Void
    let remove: () -> Void

    private var renderer: Binding<String> {
        Binding(get: { game.renderer }, set: setRenderer)
    }

    var body: some View {
        HStack(spacing: 12) {
            BoxArt(path: game.artPath)
            VStack(alignment: .leading, spacing: 2) {
                Text(game.name).font(.headline)
                Text("Steam ID \(game.appID)")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Spacer()
            Picker("Renderer", selection: renderer) { rendererOptions }
                .pickerStyle(.menu)
                .labelsHidden()
                .fixedSize()
                .help("Graphics renderer. If the game doesn't start or looks wrong, try another one.")
            if launching { ProgressView().controlSize(.small) }
            Button("Play", action: play)
                .buttonStyle(.borderedProminent)
                .disabled(launching)
            Button(action: remove) { Image(systemName: "trash") }
                .buttonStyle(.borderless)
                .help("Remove from the list")
        }
        .padding(.vertical, 4)
        .contextMenu {
            Button("Play", action: play)
            Picker("Renderer", selection: renderer) { rendererOptions }
            Divider()
            Button("Remove…", role: .destructive, action: remove)
        }
    }

    @ViewBuilder private var rendererOptions: some View {
        ForEach(Renderer.all, id: \.id) { option in
            Text(option.label).tag(option.id)
        }
    }
}

struct BoxArt: View {
    let path: String

    var body: some View {
        Group {
            if !path.isEmpty, let image = NSImage(contentsOfFile: path) {
                Image(nsImage: image).resizable().aspectRatio(contentMode: .fill)
            } else {
                ZStack {
                    Color.secondary.opacity(0.15)
                    Image(systemName: "gamecontroller").foregroundStyle(.secondary)
                }
            }
        }
        .frame(width: 40, height: 60)
        .clipShape(RoundedRectangle(cornerRadius: 4))
    }
}

struct AddGameForm: View {
    @EnvironmentObject private var library: Library
    @State private var name = ""
    @State private var steamID = ""
    @State private var adding = false
    @FocusState private var nameFocused: Bool

    private var trimmedName: String { name.trimmingCharacters(in: .whitespacesAndNewlines) }

    /// The Steam app ID, from either a bare number or a pasted store link (store.steampowered.com/app/<id>/...).
    private var appID: String? {
        let text = steamID.trimmingCharacters(in: .whitespacesAndNewlines)
        if let range = text.range(of: #"/app/[0-9]+"#, options: .regularExpression) {
            return String(text[range].dropFirst("/app/".count))
        }
        return !text.isEmpty && text.allSatisfy { $0.isASCII && $0.isNumber } ? text : nil
    }

    private var canAdd: Bool { !trimmedName.isEmpty && appID != nil && !adding }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                TextField("Name", text: $name).focused($nameFocused)
                TextField("Steam ID or store link", text: $steamID).frame(width: 180)
                Button("Add", action: add).disabled(!canAdd)
            }
            .textFieldStyle(.roundedBorder)
            .onSubmit { if canAdd { add() } }
            Text("The Steam ID is the number in the game's store link: store.steampowered.com/app/<ID>")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .padding(12)
    }

    private func add() {
        guard let appID else { return }
        adding = true
        Task {
            if await library.add(name: trimmedName, appID: appID) {
                name = ""
                steamID = ""
                nameFocused = true
            }
            adding = false
        }
    }
}
