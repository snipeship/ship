import SwiftUI
import QuickLook
import StreamProtocol

/// The chip over the stream for files and photos (docs/files-plan.md §10), in the clipboard chip's corner, which
/// waits while this one shows (files first, then the clipboard: the overview's §2.3): a transfer to the Mac with
/// its percentage and Cancel; its end for a moment ("Saved in Downloads › Sill on ‹Mac›.", or why it stopped);
/// and a file shared into Sill, "Send ‹name› to ‹Mac›?" with Send and Cancel. From the Mac: its question ("‹Mac›
/// wants to send you…", Accept, Decline), this device's Get Files waiting for the Mac's panel, the percentage and
/// Cancel, and the end with Show (Quick Look, which carries the system's Share) and Save to Photos. Which transfer
/// shows when both directions have one is DeviceFilesCopy.chip's. Placed and hidden by StreamScreen; takes no
/// touch outside itself.
struct FileChip: View {
    @ObservedObject var client: StreamClient
    /// The kept file Quick Look shows (Show).
    @State private var preview: URL?

    private var mac: String { client.macName.isEmpty ? "the Mac" : client.macName }

    /// Whether the chip shows: a transfer, its end, or a file shared into Sill, asked about while the session
    /// takes files and said why not while it cannot (an older Sill, its switch off, not paired). A locked Mac's
    /// cover says why on its own.
    static func shows(_ client: StreamClient) -> Bool {
        DeviceFilesCopy.chip(out: client.fileOut, incoming: client.fileIn) != .none
            || (client.filesShared != nil && client.filesOffering != .hidden)
    }

    var body: some View {
        let which = DeviceFilesCopy.chip(out: client.fileOut, incoming: client.fileIn)
        ZStack(alignment: .trailing) {
            if which == .incoming, let i = client.fileIn, i.phase == .asking || i.phase == .picking {
                incoming(i).transition(.opacity)
            } else if let shared = client.filesShared, client.filesOffering == .yes, !OutgoingFiles.holdsMoves(client.fileOut) {
                question(shared)
                    .transition(.opacity)
            } else if let shared = client.filesShared, [.older, .off, .notPaired].contains(client.filesOffering),
                      let why = DeviceFilesCopy.footnote(client.filesOffering, mac: mac, device: StreamClient.deviceWord) {
                blocked(shared, why)
                    .transition(.opacity)
            } else if which == .incoming, let i = client.fileIn {
                incoming(i).transition(.opacity)
            } else if which == .outgoing, let out = client.fileOut {
                if out.isOver { result(out).transition(.opacity) } else { running(out).transition(.opacity) }
            }
        }
        .dynamicTypeSize(...DynamicTypeSize.xxLarge)
        .animation(.smooth(duration: 0.25), value: client.fileOut?.serial)
        .animation(.smooth(duration: 0.25), value: client.fileOut?.isOver)
        .animation(.smooth(duration: 0.25), value: client.fileIn?.serial)
        .animation(.smooth(duration: 0.25), value: client.fileIn?.isOver)
        .animation(.smooth(duration: 0.25), value: client.filesShared)
        .quickLookPreview($preview, in: keptURLs)
    }

    /// The last transfer from the Mac's kept files, for Quick Look.
    private var keptURLs: [URL] {
        guard let i = client.fileIn, let folder = i.folder, case .done(let kept) = i.phase else { return [] }
        return kept.map { folder.appendingPathComponent($0) }
    }

    /// A transfer from the Mac, in its phase.
    @ViewBuilder private func incoming(_ i: IncomingFiles) -> some View {
        switch i.phase {
        case .asking: incomingQuestion(i)
        case .picking, .receiving: incomingRunning(i)
        case .done: incomingDone(i)
        case .stopped: incomingStopped(i)
        }
    }

    /// The Mac's question: on one row where its words fit beside Decline and Accept, else (the iPhone Duo's cover,
    /// a narrow Slide Over) the words above the buttons, whole, so the file's name is never cut away.
    private func incomingQuestion(_ i: IncomingFiles) -> some View {
        let title = DeviceFilesCopy.incomingTitle(i, mac: mac, device: StreamClient.deviceWord)
        let icon = Image(systemName: "arrow.down.doc")
            .font(.footnote.weight(.semibold))
            .foregroundStyle(Palette.barLabel)
            .accessibilityHidden(true)
        let words = Text(title)
            .font(.footnote.weight(.semibold))
            .foregroundStyle(Palette.text)
        return ViewThatFits(in: .horizontal) {
            HStack(spacing: 10) {
                icon
                words.lineLimit(2).truncationMode(.middle).layoutPriority(-1)
                incomingButtons
            }
            .chipPlate()
            VStack(alignment: .trailing, spacing: 8) {
                HStack(alignment: .firstTextBaseline, spacing: 10) {
                    icon
                    words.lineLimit(4).truncationMode(.middle).fixedSize(horizontal: false, vertical: true)
                    Spacer(minLength: 0)
                }
                HStack(spacing: 8) { incomingButtons }
            }
            .chipPlate(stacked: true)
        }
        .accessibilityElement(children: .contain)
    }

    @ViewBuilder private var incomingButtons: some View {
        Button(DeviceFilesCopy.decline) { client.declineIncoming() }
            .buttonStyle(ChipButtonStyle())
        Button(DeviceFilesCopy.accept) { client.acceptIncoming() }
            .buttonStyle(ChipButtonStyle(primary: true))
    }

    private func incomingRunning(_ i: IncomingFiles) -> some View {
        let title = DeviceFilesCopy.incomingTitle(i, mac: mac, device: StreamClient.deviceWord)
        let detail = DeviceFilesCopy.incomingDetail(i)
        return HStack(spacing: 10) {
            Image(systemName: i.phase == .picking ? "folder" : "arrow.down.doc")
                .font(.footnote.weight(.semibold))
                .foregroundStyle(Palette.barLabel)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 3) {
                Text(title)
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(Palette.text)
                    .lineLimit(1)
                    .truncationMode(.middle)
                if let detail {
                    Text(detail)
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(Palette.barLabel)
                        .lineLimit(1)
                }
                if i.phase == .receiving {
                    ProgressView(value: i.fraction)
                        .tint(Palette.accent)
                        .frame(maxWidth: 160)
                }
            }
            .layoutPriority(-1)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(title)
            .accessibilityValue(detail ?? "")
            .accessibilityAddTraits(.updatesFrequently)
            ChipClose(label: i.phase == .picking ? DeviceFilesCopy.cancelPickSpoken : DeviceFilesCopy.cancelReceivingSpoken) { client.cancelIncoming() }
        }
        .chipPlate(lasting: true)
        .accessibilityElement(children: .contain)
    }

    private func incomingDone(_ i: IncomingFiles) -> some View {
        let photos = i.photos
        return HStack(spacing: 10) {
            Image(systemName: "checkmark.circle.fill")
                .foregroundStyle(Palette.good)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 3) {
                Text(DeviceFilesCopy.incomingTitle(i, mac: mac, device: StreamClient.deviceWord))
                    .font(.footnote)
                    .foregroundStyle(Palette.text)
                    .fixedSize(horizontal: false, vertical: true)
                if let r = client.photosResult {
                    Text(DeviceFilesCopy.photosLine(r))
                        .font(.caption)
                        .foregroundStyle(Palette.barLabel)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .layoutPriority(-1)
            Button(DeviceFilesCopy.show) { preview = keptURLs.first }
                .buttonStyle(ChipButtonStyle())
            if !photos.isEmpty, client.photosResult == nil {
                Button(DeviceFilesCopy.saveToPhotos(count: photos.count)) { client.saveToPhotos() }
                    .buttonStyle(ChipButtonStyle(primary: true))
            }
        }
        .chipPlate()
        .accessibilityElement(children: .contain)
    }

    private func incomingStopped(_ i: IncomingFiles) -> some View {
        let warns = DeviceFilesCopy.incomingWarns(i)
        let title = DeviceFilesCopy.incomingTitle(i, mac: mac, device: StreamClient.deviceWord)
        return ChipNote(symbol: warns ? "exclamationmark.triangle.fill" : "xmark.circle", warning: warns, text: title)
    }

    private func running(_ out: OutgoingFiles) -> some View {
        HStack(spacing: 10) {
            Image(systemName: "arrow.up.doc")
                .font(.footnote.weight(.semibold))
                .foregroundStyle(Palette.barLabel)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 3) {
                Text(DeviceFilesCopy.title(out, mac: mac, device: StreamClient.deviceWord))
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(Palette.text)
                    .lineLimit(1)
                    .truncationMode(.middle)
                if let detail = DeviceFilesCopy.detail(out, mac: mac) {
                    Text(detail)
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(Palette.barLabel)
                        .lineLimit(1)
                }
                if out.phase == .sending || out.phase == .finishing {
                    ProgressView(value: out.fraction)
                        .tint(Palette.accent)
                        .frame(maxWidth: 160)
                }
            }
            .layoutPriority(-1)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(DeviceFilesCopy.title(out, mac: mac, device: StreamClient.deviceWord))
            .accessibilityValue(DeviceFilesCopy.detail(out, mac: mac) ?? "")
            .accessibilityAddTraits(.updatesFrequently)
            ChipClose(label: DeviceFilesCopy.cancelSpoken) { client.cancelFiles() }
        }
        .chipPlate(lasting: true)
        .accessibilityElement(children: .contain)
    }

    private func result(_ out: OutgoingFiles) -> some View {
        let warns = DeviceFilesCopy.warns(out)
        return ChipNote(symbol: warns ? "exclamationmark.triangle.fill" : (out.phase.isDone ? "checkmark.circle.fill" : "xmark.circle"),
                        warning: warns, text: DeviceFilesCopy.title(out, mac: mac, device: StreamClient.deviceWord))
    }

    /// A shared file this session cannot send: why (the rows' footnote's words), and Cancel.
    private func blocked(_ shared: FilesShared, _ why: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Image(systemName: "exclamationmark.triangle.fill")
                .foregroundStyle(Palette.signal)
                .accessibilityHidden(true)
            Text(why)
                .font(.footnote)
                .foregroundStyle(Palette.text)
                .fixedSize(horizontal: false, vertical: true)
                .layoutPriority(-1)
            ChipClose(label: "Don’t send \(DeviceFilesCopy.what(shared.names))") { client.cancelShared() }
        }
        .chipPlate()
        .accessibilityElement(children: .contain)
    }

    private func question(_ shared: FilesShared) -> some View {
        HStack(spacing: 10) {
            Image(systemName: "square.and.arrow.up")
                .font(.footnote.weight(.semibold))
                .foregroundStyle(Palette.barLabel)
                .accessibilityHidden(true)
            Text(DeviceFilesCopy.sendShared(shared.names, mac: mac))
                .font(.footnote.weight(.semibold))
                .foregroundStyle(Palette.text)
                .lineLimit(2)
                .truncationMode(.middle)
                .layoutPriority(-1)
            Button(DeviceFilesCopy.send) { client.sendShared() }
                .buttonStyle(ChipButtonStyle(primary: true))
            ChipClose(label: DeviceFilesCopy.cancel) { client.cancelShared() }
        }
        .chipPlate()
        .accessibilityElement(children: .contain)
    }
}

private extension OutgoingFiles.Phase {
    var isDone: Bool { if case .done = self { return true }; return false }
}
