// SPDX-License-Identifier: MPL-2.0

import SwiftUI

// A patch's locations: one list of equals, each a name, an address and an
// optional marker (web ADR 2026-12-12, `patchLocations.js`,
// `LocationsEditor.svelte`). None is the main one, whatever its order.

struct PatchLocation: Codable, Hashable {
    /// Names a row on the server; empty for the first and for a new one.
    var id: String? = nil
    var label: String? = nil
    var address: String? = nil
    var latitude: Double? = nil
    var longitude: Double? = nil

    static let most = 10, longestLabel = 60, longestAddress = 200

    var point: MapPoint? {
        get {
            guard let latitude, let longitude else { return nil }
            let point = MapPoint(latitude: latitude, longitude: longitude)
            return point.isValid ? point : nil
        }
        set { latitude = newValue?.latitude; longitude = newValue?.longitude }
    }
    /// Its name, or its address when nobody named it. One that is only a
    /// marker has no words of its own.
    var name: String {
        for text in [label, address] {
            let words = (text ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            if !words.isEmpty { return words }
        }
        return "Map location"
    }
    /// "12 Example Street · On the map", under the name.
    var detail: String {
        let named = !(label ?? "").isEmpty, address = address ?? ""
        return (named && !address.isEmpty ? "\(address) · " : "") + (point == nil ? "Not on the map" : "On the map")
    }
    /// What the server keeps: an entry with an address or a marker.
    var worthKeeping: Bool { !(address ?? "").trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || point != nil }
}

extension Patch {
    /// The whole list, or the one location an older quilt's payload carries
    /// on the patch itself.
    var places: [PatchLocation] {
        if let locations { return locations }
        let only = PatchLocation(address: address, latitude: latitude, longitude: longitude)
        return only.worthKeeping ? [only] : []
    }
}

/// `PUT nodes/{slug}/locations`: the whole list, in order.
struct LocationsBody: Encodable, Equatable {
    struct Entry: Encodable, Equatable {
        let id: String?
        let label: String
        let address: String
        let latitude: Double?
        let longitude: Double?
        private enum CodingKeys: String, CodingKey { case id, label, address, latitude, longitude }
        func encode(to encoder: Encoder) throws {
            var c = encoder.container(keyedBy: CodingKeys.self)
            try c.encodeIfPresent(id, forKey: .id)
            try c.encode(label, forKey: .label)
            try c.encode(address, forKey: .address)
            // Both halves always, as null when there is no marker.
            try c.encode(latitude, forKey: .latitude)
            try c.encode(longitude, forKey: .longitude)
        }
    }
    let locations: [Entry]
    init(_ list: [PatchLocation]) {
        func trimmed(_ text: String?) -> String { (text ?? "").trimmingCharacters(in: .whitespacesAndNewlines) }
        locations = list.map {
            Entry(id: ($0.id ?? "").isEmpty ? nil : $0.id, label: trimmed($0.label), address: trimmed($0.address),
                  latitude: $0.point?.latitude, longitude: $0.point?.longitude)
        }
    }
}

extension PatchworkAPI {
    func setLocations(slug: String, _ list: [PatchLocation]) async throws {
        try await sendVoid("PUT", "nodes/\(slug)/locations", body: LocationsBody(list))
    }
}

// MARK: - About

/// Every location with words, in the order the patch keeps them. One that is
/// only a marker is left to the map.
struct PatchPlacesList: View {
    let places: [PatchLocation]
    var body: some View {
        ForEach(Array(written.enumerated()), id: \.offset) { _, place in
            VStack(alignment: .leading, spacing: 6) {
                Label {
                    VStack(alignment: .leading, spacing: 1) {
                        if let label = place.label, !label.isEmpty { Text(label).font(Font.pw.subheadlineSemibold) }
                        if let address = place.address, !address.isEmpty { Text(address) }
                    }
                    .fixedSize(horizontal: false, vertical: true)
                } icon: { Image(systemName: "mappin.and.ellipse") }
                if let url = Self.directions(place) {
                    Link("Get directions", destination: url).exitLink()
                        .accessibilityLabel("Get directions to \(place.name)")
                }
            }
            .accessibilityIdentifier("patchLocation")
        }
    }
    private var written: [PatchLocation] { places.filter { !($0.address ?? "").isEmpty || !($0.label ?? "").isEmpty } }
    private static func directions(_ place: PatchLocation) -> URL? {
        guard let address = place.address, !address.isEmpty else { return nil }
        var parts = URLComponents(string: "https://maps.apple.com/")!
        parts.queryItems = [URLQueryItem(name: "daddr", value: address)]
        return parts.url
    }
}

// MARK: - The form's field

/// The list in the edit form. Nothing is sent until the form is saved.
struct LocationsField: View {
    @Binding var list: [PatchLocation]
    /// Where a map opens when there is nothing to open it on.
    let center: MapPoint?
    @State private var editing: Editing?
    private struct Editing: Identifiable { let id: Int; let location: PatchLocation }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            ForEach(Array(list.enumerated()), id: \.offset) { index, place in
                HStack(spacing: 4) {
                    Button { editing = Editing(id: index, location: place) } label: {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(place.name).font(Font.pw.body).foregroundStyle(Color.pwText)
                            Text(place.detail).font(Font.pw.caption).foregroundStyle(Color.pwTextMuted)
                        }
                        .multilineTextAlignment(.leading)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityHint("Edits this location")
                    .accessibilityIdentifier("location-\(index)")
                    Menu {
                        if index > 0 { Button("Move up", systemImage: "arrow.up") { list.swapAt(index, index - 1) } }
                        if index < list.count - 1 { Button("Move down", systemImage: "arrow.down") { list.swapAt(index, index + 1) } }
                        Button("Remove location", systemImage: "trash", role: .destructive) { list.remove(at: index) }
                    } label: {
                        Image(systemName: "ellipsis").foregroundStyle(Color.pwText).frame(width: 44, height: 44).contentShape(Rectangle())
                    }
                    .accessibilityLabel("More for \(place.name)")
                    .accessibilityIdentifier("locationMenu-\(index)")
                }
                .fieldStyle()
            }
            if list.count < PatchLocation.most {
                Button { editing = Editing(id: list.count, location: PatchLocation()) } label: {
                    Text("Add location").font(Font.pw.subheadline).tapTarget()
                }
                .buttonStyle(.plain)
                .inkAction("plus")
                .accessibilityIdentifier("addLocation")
            }
        }
        .quiltSheet(item: $editing) { asked in
            LocationSheet(location: asked.location, isNew: asked.id == list.count, center: center) { saved in
                if asked.id < list.count { list[asked.id] = saved } else { list.append(saved) }
            }
        }
    }
}

/// One location: its name, its address, and the marker, which are separate
/// acts (web ADR 082): an address may propose a point, and only a person
/// puts one on the map.
private struct LocationSheet: View {
    @EnvironmentObject private var session: QuiltSession
    @Environment(\.dismiss) private var dismiss
    @State private var draft: PatchLocation
    let isNew: Bool
    let center: MapPoint?
    let done: (PatchLocation) -> Void
    @State private var label: String
    @State private var address: String
    @State private var picking = false
    @State private var lookingUp = false
    @State private var suggestion: PlaceSuggestion?

    init(location: PatchLocation, isNew: Bool, center: MapPoint?, done: @escaping (PatchLocation) -> Void) {
        _draft = State(initialValue: location)
        _label = State(initialValue: location.label ?? "")
        _address = State(initialValue: location.address ?? "")
        self.isNew = isNew
        self.center = center
        self.done = done
    }
    private var ready: PatchLocation {
        var copy = draft
        copy.label = String(label.trimmingCharacters(in: .whitespacesAndNewlines).prefix(PatchLocation.longestLabel))
        copy.address = String(address.trimmingCharacters(in: .whitespacesAndNewlines).prefix(PatchLocation.longestAddress))
        return copy
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    VStack(alignment: .leading, spacing: 6) {
                        FieldTitle(title: "Name", required: false)
                        TextField("e.g. Studio", text: $label).fieldStyle().accessibilityIdentifier("locationName")
                    }
                    VStack(alignment: .leading, spacing: 6) {
                        FieldTitle(title: "Address", required: false)
                        TextField("e.g. your town or neighborhood", text: $address)
                            .textContentType(.fullStreetAddress).fieldStyle().accessibilityIdentifier("locationAddress")
                    }
                    VStack(alignment: .leading, spacing: 6) {
                        FieldTitle(title: "Map location", required: false)
                        marker
                    }
                }
                .padding(20)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .background(Color.pwGround.ignoresSafeArea())
            .scrollDismissesKeyboard(.interactively)
            .navigationTitle(isNew ? "Add location" : "Edit location").navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { done(ready); dismiss() }.disabled(!ready.worthKeeping)
                        .accessibilityIdentifier("locationDone")
                }
            }
        }
    }

    @ViewBuilder private var marker: some View {
        if picking {
            PlacePicker(seed: suggestion?.point ?? draft.point ?? center, provisional: suggestion?.point != nil,
                        label: suggestion?.label) { point in
                withAnimation { draft.point = point; picking = false; suggestion = nil }
            } onCancel: {
                withAnimation { picking = false; suggestion = nil }
            }
        } else if lookingUp {
            Text("Looking for this address...").font(Font.pw.subheadline).foregroundStyle(Color.pwTextMuted)
        } else {
            Text((draft.point == nil ? "Not on the map." : "On the map.")
                 + " The marker can be approximate, and is separate from the address.")
                .font(Font.pw.caption).foregroundStyle(Color.pwTextMuted)
                .fixedSize(horizontal: false, vertical: true)
            ActsRow(spacing: 20) {
                Button { Task { await openMap() } } label: {
                    Text(draft.point == nil ? "Set map location" : "Adjust map location").font(Font.pw.subheadline).tapTarget()
                }
                .buttonStyle(.plain)
                .inkAction("mappin.and.ellipse")
                .accessibilityIdentifier("locationMap")
                if draft.point != nil {
                    Button { withAnimation { draft.point = nil } } label: {
                        Text("Remove from map").font(Font.pw.subheadline).foregroundStyle(Color.pwText).tapTarget()
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }

    /// The lookup runs only for a location nobody has placed.
    private func openMap() async {
        suggestion = nil
        if draft.point == nil, PlaceSuggestion.worthLookingUp(address) {
            lookingUp = true
            suggestion = await session.api.suggestPlace(address)
            lookingUp = false
        }
        withAnimation { picking = true }
    }
}
