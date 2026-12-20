import SwiftUI
import AppKit

struct CoverThumb: View {
    var cover: CoverArt?
    var size: CGFloat = 44
    var body: some View {
        Group {
            if let c = cover, let img = NSImage(data: c.data) {
                Image(nsImage: img).resizable().scaledToFill()
            } else {
                ZStack { Rectangle().fill(.quaternary); Image(systemName: "photo").foregroundStyle(.secondary) }
            }
        }
        .frame(width: size, height: size).clipShape(RoundedRectangle(cornerRadius: 5))
        .accessibilityLabel(cover == nil ? "Pas de pochette" : "Pochette de l’album")
    }
}

func warningText(_ w: AlbumWarning) -> String {
    switch w {
    case .missingCover: return "pochette manquante"
    case .missingTrackNumbers: return "numéros de pistes manquants"
    case .duplicateTrackNumbers: return "numéros de pistes en double"
    case .missingAlbumTitle: return "titre d’album manquant"
    case .missingArtist: return "artiste manquant"
    case .inconsistentAlbumTags: return "tags d’album incohérents"
    case .lowResolutionCover: return "pochette basse résolution"
    }
}

struct AlbumListView: View {
    @Environment(AppModel.self) private var model
    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Text("\(model.albums.count) album\(model.albums.count > 1 ? "s" : "") · \(model.allTracks.count) pistes").font(.headline)
                Spacer()
                if let n = model.notice { Text(n).font(.caption).foregroundStyle(.orange) }
            }.padding(.horizontal, 14).padding(.vertical, 8)
            Divider()
            List {
                ForEach(model.albums) { album in
                    Section { 
                        ForEach(album.tracks) { t in TrackRow(track: t, phase: model.phase) }
                    } header: { AlbumHeader(album: album) }
                }
            }
            .listStyle(.inset)
        }
    }
}

struct AlbumHeader: View {
    @Environment(AppModel.self) private var model
    let album: Album
    var body: some View {
        HStack(spacing: 10) {
            CoverThumb(cover: album.cover)
            VStack(alignment: .leading, spacing: 2) {
                Text(album.title.isEmpty ? "Album sans titre" : album.title).font(.headline)
                Text("\(album.albumArtist.isEmpty ? "Artiste inconnu" : album.albumArtist)" + (album.year.map { " · \($0)" } ?? "") + " · \(album.tracks.count) pistes")
                    .font(.caption).foregroundStyle(.secondary)
                if !album.warnings.isEmpty {
                    Label(album.warnings.map(warningText).joined(separator: " · "), systemImage: "exclamationmark.triangle.fill")
                        .font(.caption).foregroundStyle(.orange)
                }
            }
            Spacer()
            if model.phase == .loaded {
                Button { model.onlineAlbumID = album.id } label: { Image(systemName: "globe") }
                    .help("Rechercher en ligne… (⇧⌘M)").accessibilityLabel("Rechercher en ligne")
                Button("Aperçu…") { model.editingAlbumID = album.id }
            }
        }
        .padding(.vertical, 4).textCase(nil)
    }
}

struct TrackRow: View {
    @Environment(AppModel.self) private var model
    let track: Track
    let phase: Phase
    var body: some View {
        HStack {
            Text(track.trackNumber.map { String(format: "%02d", $0) } ?? "--").monospacedDigit().foregroundStyle(.secondary).frame(width: 24)
            Text(track.title).strikethrough(!track.includeInConversion).lineLimit(1)
            Spacer()
            trailing
        }
        .opacity(track.includeInConversion ? 1 : 0.45)
        .accessibilityElement(children: .combine)
    }
    @ViewBuilder var trailing: some View {
        switch track.status {
        case .converting(let p):
            ProgressView(value: p).frame(width: 90); Text("\(Int(p * 100)) %").font(.caption).monospacedDigit().frame(width: 40, alignment: .trailing)
        case .done:
            Label(model.outputName(for: track) ?? "Converti", systemImage: "checkmark.circle.fill").labelStyle(.iconOnly).foregroundStyle(.green)
            Text(Estimate.time(track.duration)).foregroundStyle(.secondary).monospacedDigit()
        case .failed(let m):
            Text(m).font(.caption).foregroundStyle(.red).lineLimit(1)
            Image(systemName: "exclamationmark.circle.fill").foregroundStyle(.red)
        case .skipped:
            Text("Déjà existant").font(.caption).foregroundStyle(.secondary)
        case .pending:
            if phase == .converting { Text("En attente").font(.caption).foregroundStyle(.secondary) }
            else {
                Text(Estimate.time(track.duration)).foregroundStyle(.secondary).monospacedDigit()
                Text("≈ " + Estimate.size(Int64(Estimate.bytes(duration: track.duration, quality: model.settings.quality)))).font(.caption).foregroundStyle(.secondary).frame(width: 64, alignment: .trailing)
                if phase == .loaded {
                    Button { model.removeTrack(track.id) } label: { Image(systemName: track.includeInConversion ? "xmark" : "plus") }
                        .buttonStyle(.borderless).accessibilityLabel(track.includeInConversion ? "Exclure la piste" : "Inclure la piste")
                }
            }
        }
    }
}
