import SwiftUI
import Observation

@Observable @MainActor
final class OnlineViewModel {
    struct Row: Identifiable { var id: String { c.id }; var c: ReleaseCandidate; var score: Double }
    var rows: [Row] = []
    var loading = false
    var error: String?
    var offline = false
    var selected: String?
    var diff: MetadataDiff?
    var bestID: String?

    let scorer = MatchScorer()

    func search(album: Album, provider: MusicBrainzProvider) async {
        loading = true; error = nil; offline = false; rows = []; diff = nil
        defer { loading = false }
        do {
            let n = album.tracks.count
            let cands = try await provider.searchCandidates(albumTitle: album.title, artist: album.albumArtist, trackCount: n)
            rows = cands.map { Row(c: $0, score: scorer.score(album: album, candidate: $0)) }.sorted { $0.score > $1.score }
            if rows.isEmpty { error = "Aucun résultat." }
            if let i = scorer.autoSelect(rows.map { $0.score * 100 }) { bestID = rows[i].id }
        } catch OnlineError.offline { offline = true }
        catch { self.error = "Erreur réseau : \(error.localizedDescription)" }
    }

    func preview(album: Album, id: String, provider: MusicBrainzProvider) async {
        loading = true; error = nil; defer { loading = false }
        do {
            let full = try await provider.lookupFull(id: id)
            let cover = try? await provider.fetchCover(releaseID: id, releaseGroupID: full.releaseGroupID)
            diff = MetadataDiff.make(album: album, details: full.details, cover: cover ?? nil, genre: full.genres.first)
        } catch OnlineError.offline { offline = true }
        catch { self.error = "Erreur : \(error.localizedDescription)" }
    }
}

struct OnlineSheet: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    let albumID: UUID
    @State private var vm = OnlineViewModel()

    private var album: Album { model.albums.first { $0.id == albumID } ?? Album(title: "", albumArtist: "", tracks: []) }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Résultats en ligne").font(.title3.bold())
            Text("Envoi : artiste, album, nombre de pistes et année uniquement (texte). Aucun audio, chemin ni nom de fichier.")
                .font(.caption).foregroundStyle(.secondary)
            if !model.settings.onlineEnabled {
                Label("La recherche en ligne est désactivée dans les Réglages.", systemImage: "wifi.slash")
                Button("Activer") { model.settings.onlineEnabled = true; Task { await vm.search(album: album, provider: model.provider) } }
            } else if vm.offline {
                Label("Hors ligne : la conversion fonctionne normalement, la recherche en ligne est indisponible.", systemImage: "wifi.slash")
                Button("Réessayer") { Task { await vm.search(album: album, provider: model.provider) } }
            } else if let diff = vm.diff {
                DiffView(diff: Binding(get: { vm.diff ?? diff }, set: { vm.diff = $0 }))
            } else {
                List(vm.rows) { r in
                    Button { vm.selected = r.id; Task { await vm.preview(album: album, id: r.id, provider: model.provider) } } label: {
                        HStack {
                            VStack(alignment: .leading) {
                                Text(r.c.title).font(.headline)
                                Text("\(r.c.artist)" + (r.c.year.map { " · \($0)" } ?? "") + (r.c.trackCount.map { " · \($0) pistes" } ?? ""))
                                    .font(.caption).foregroundStyle(.secondary)
                            }
                            Spacer()
                            if r.id == vm.bestID { Text("Meilleure correspondance").font(.caption).foregroundStyle(.green) }
                            Text("\(Int(r.score * 100)) %").monospacedDigit()
                        }.contentShape(Rectangle())
                    }.buttonStyle(.plain)
                }.frame(minHeight: 200)
                if let e = vm.error { Text(e).foregroundStyle(.orange).font(.callout) }
                Text("Requête : \(album.albumArtist) · \(album.title) · \(album.tracks.count) pistes").font(.caption).foregroundStyle(.secondary)
            }
            if vm.loading { ProgressView().controlSize(.small) }
            HStack {
                if vm.diff != nil { Button("Retour") { vm.diff = nil } }
                else { Button("Relancer") { Task { await vm.search(album: album, provider: model.provider) } } }
                Text("Données MusicBrainz, pochettes Cover Art Archive").font(.caption).foregroundStyle(.secondary)
                Spacer()
                Button("Annuler") { dismiss() }.keyboardShortcut(.cancelAction)
                if let d = vm.diff {
                    Button("Appliquer") { model.updateAlbum(albumID) { $0 = d.apply(to: $0) }; dismiss() }
                        .buttonStyle(.borderedProminent).keyboardShortcut(.defaultAction)
                }
            }
        }
        .padding(18).frame(width: 600, height: 480)
        .task { if model.settings.onlineEnabled { await vm.search(album: album, provider: model.provider) } }
    }
}

struct DiffView: View {
    @Binding var diff: MetadataDiff
    func name(_ f: MetadataDiff.Field) -> String {
        switch f {
        case .cover: return "Pochette"
        case .albumTitle: return "Titre de l’album"
        case .albumArtist: return "Artiste de l’album"
        case .year: return "Année"
        case .genre: return "Genre"
        case .trackTitle: return "Titre de piste"
        case .mbids: return "Identifiants MusicBrainz"
        }
    }
    var body: some View {
        if diff.changes.isEmpty { Text("Aucune différence : les métadonnées correspondent déjà.").foregroundStyle(.secondary) }
        List {
            ForEach($diff.changes) { $c in
                HStack(alignment: .top) {
                    Toggle("", isOn: $c.isSelected).labelsHidden()
                    VStack(alignment: .leading, spacing: 2) {
                        Text(name(c.id)).font(.caption).foregroundStyle(.secondary)
                        if c.id == .cover, let nc = diff.newCover { CoverThumb(cover: nc, size: 60) }
                        Text(c.old ?? "—").strikethrough(c.old != nil && c.isOverwrite).foregroundStyle(.secondary).lineLimit(1)
                        Text(c.new ?? "—").lineLimit(1)
                    }
                }
            }
        }.frame(minHeight: 220)
    }
}
