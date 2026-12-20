import SwiftUI
import UniformTypeIdentifiers

struct ContentView: View {
    @Environment(AppModel.self) private var model
    @State private var targeted = false

    var body: some View {
        @Bindable var m = model
        VStack(spacing: 0) {
            Group {
                switch model.phase {
                case .empty: DropZoneView()
                default: AlbumListView()
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            Divider()
            BottomBar().padding(.horizontal, 14).padding(.vertical, 10)
        }
        .frame(minWidth: 560, minHeight: 420)
        .overlay {
            if targeted {
                RoundedRectangle(cornerRadius: 10).strokeBorder(Color.accentColor, style: StrokeStyle(lineWidth: 2, dash: [6]))
                    .background(Color.accentColor.opacity(0.06)).padding(6).allowsHitTesting(false)
            }
        }
        .dropDestination(for: URL.self) { urls, _ in
            model.importURLs(urls); return true
        } isTargeted: { targeted = $0 }
        .sheet(item: Binding(get: { model.editingAlbumID.map(IDBox.init) }, set: { model.editingAlbumID = $0?.id })) { box in
            AlbumEditorSheet(albumID: box.id)
        }
        .sheet(item: Binding(get: { model.onlineAlbumID.map(IDBox.init) }, set: { model.onlineAlbumID = $0?.id })) { box in
            OnlineSheet(albumID: box.id)
        }
        .overlay { if model.isLoading { ProgressView("Lecture des fichiers…").padding(20).background(.regularMaterial, in: RoundedRectangle(cornerRadius: 10)) } }
    }
}

struct IDBox: Identifiable { let id: UUID }

struct DropZoneView: View {
    @Environment(AppModel.self) private var model
    var body: some View {
        VStack(spacing: 12) {
            Image(systemName: "music.note.list").font(.system(size: 44, weight: .light)).foregroundStyle(.secondary)
            Text("Déposer des fichiers ou un dossier FLAC").font(.title3)
            Text("Ou un dossier d’album (sous-dossiers CD1, CD2… inclus)").font(.callout).foregroundStyle(.secondary)
            Button("Ajouter… (fichiers ou dossiers)") { model.openPanel() }.padding(.top, 4)
            if let n = model.notice { Text(n).font(.callout).foregroundStyle(.orange) }
        }
        .padding(30)
        .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(.tertiary, style: StrokeStyle(lineWidth: 1.5, dash: [6])).padding(16))
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Zone de dépôt de fichiers FLAC")
    }
}

struct BottomBar: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        @Bindable var m = model
        switch model.phase {
        case .converting:
            HStack(spacing: 12) {
                Text("Total : \(model.doneCount + model.failedCount) sur \(model.totalCount)").monospacedDigit()
                ProgressView(value: model.overall).accessibilityLabel("Progression globale")
                Text("\(Int(model.overall * 100)) %").monospacedDigit().frame(width: 44, alignment: .trailing)
                Text(Estimate.label(model.settings.quality)).font(.caption).foregroundStyle(.secondary)
                Button("Annuler", role: .cancel) { model.cancel() }.keyboardShortcut(".", modifiers: .command)
            }
        case .done:
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("\(model.doneCount) fichiers convertis" + (model.failedCount > 0 ? " · \(model.failedCount) en erreur" : "")).font(.headline)
                    Text("\(Estimate.size(model.bytesIn)) → \(Estimate.size(model.bytesOut))").font(.caption).foregroundStyle(.secondary)
                }
                Spacer()
                if model.failedCount > 0 { Button("Réessayer les erreurs") { model.retryFailed() } }
                Button("Nouvelle conversion") { model.newConversion() }
                Button("Afficher dans le Finder") { model.revealInFinder() }.buttonStyle(.borderedProminent)
            }
        default:
            VStack(spacing: 8) {
                QualityPicker(quality: $m.settings.quality)
                HStack {
                    Button("Ajouter…") { model.openPanel() }
                    OutputMenu()
                    Spacer()
                    if model.phase == .loaded {
                        Button("Vider") { model.clearAll() }
                        Text("≈ \(Estimate.size(model.estimatedBytes))").font(.caption).foregroundStyle(.secondary)
                    }
                    Button("Convertir \(model.phase == .loaded ? "\(model.selectedTracks.count) pistes" : "")") { model.convert() }
                        .buttonStyle(.borderedProminent).keyboardShortcut(.return, modifiers: .command)
                        .disabled(!model.canConvert)
                }
            }
        }
    }
}

struct OutputMenu: View {
    @Environment(AppModel.self) private var model
    var body: some View {
        @Bindable var m = model
        Menu {
            Button("Même dossier que les FLAC") { model.settings.outputDirMode = .sameFolder }
            Button("Choisir…") { model.chooseOutputDir() }
        } label: {
            if model.settings.outputDirMode == .sameFolder { Text("Sortie : même dossier") }
            else { Text("Sortie : " + (model.settings.customOutputDir.map { ($0.path as NSString).abbreviatingWithTildeInPath } ?? "—")) }
        }
        .menuStyle(.borderlessButton).fixedSize()
        .accessibilityLabel("Dossier de sortie")
    }
}

struct QualityPicker: View {
    @Binding var quality: AudioQuality
    var body: some View {
        VStack(spacing: 6) {
            Picker("Qualité", selection: Binding(get: { quality.preset }, set: { p in
                let old = quality
                quality = AudioQuality.from(preset: p)
                if p == .custom { quality.mode = old.mode; quality.vbrLevel = old.vbrLevel; quality.cbrKbps = old.cbrKbps }
            })) {
                Text("Standard").tag(QualityPreset.standard)
                Text("Haute").tag(QualityPreset.high)
                Text("Maximale").tag(QualityPreset.max)
                Text("Personnalisé").tag(QualityPreset.custom)
            }
            .pickerStyle(.segmented).labelsHidden().accessibilityLabel("Qualité MP3")
            HStack {
                if quality.preset == .custom {
                    Picker("Mode", selection: $quality.mode) {
                        Text("VBR").tag(EncodingMode.vbr); Text("CBR").tag(EncodingMode.cbr)
                    }.pickerStyle(.segmented).frame(width: 110).labelsHidden()
                    if quality.mode == .vbr {
                        Text("V9").font(.caption).foregroundStyle(.secondary)
                        Slider(value: Binding(get: { Double(9 - quality.vbrLevel) }, set: { quality.vbrLevel = 9 - Int($0.rounded()) }), in: 0...9, step: 1)
                            .accessibilityLabel("Niveau VBR")
                        Text("V0").font(.caption).foregroundStyle(.secondary)
                    } else {
                        Picker("Débit", selection: $quality.cbrKbps) {
                            ForEach([96, 112, 128, 160, 192, 224, 256, 320], id: \.self) { Text("\($0) kb/s").tag($0) }
                        }.labelsHidden().frame(width: 120)
                        Spacer()
                    }
                } else { Spacer() }
                Text(Estimate.label(quality)).font(.caption).foregroundStyle(.secondary)
            }
        }
    }
}
