import SwiftUI
import RoundRobinCore

struct BulkPasteSheet: View {
    let existingNames: [String]
    var onAdd: ([String]) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var text = ""
    @FocusState private var editorFocused: Bool

    private var parsed: BulkParseResult {
        PlayerNameParser.parseBulk(text, existing: existingNames)
    }

    private var capacityMessage: String? {
        RosterCapacity.bulkAddMessage(currentCount: existingNames.count, parsedCount: parsed.validNames.count)
    }

    private var canAdd: Bool {
        !parsed.validNames.isEmpty && capacityMessage == nil
    }

    var body: some View {
        NavigationStack {
            VStack(alignment: .leading, spacing: 14) {
                ZStack(alignment: .topLeading) {
                    TextEditor(text: $text)
                        .focused($editorFocused)
                        .frame(minHeight: 160)
                        .padding(8)
                        .background(Color(.secondarySystemBackground), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                        .accessibilityLabel("Paste player names")

                    if text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                        VStack(alignment: .leading, spacing: 12) {
                            Text("Paste names separated by lines, commas, or tabs.")
                                .foregroundStyle(.secondary)
                                .padding(.horizontal, 14)
                                .padding(.top, 16)
                            PasteButton(payloadType: String.self) { strings in
                                text = strings.joined(separator: "\n")
                            }
                            .padding(.horizontal, 14)
                        }
                    }
                }

                if !parsed.validNames.isEmpty {
                    Text("Ready to add")
                        .font(.subheadline.weight(.semibold))
                    FlowChips(names: parsed.validNames)
                }

                if !parsed.skippedDuplicates.isEmpty {
                    Text("Skipped duplicates: \(parsed.skippedDuplicates.joined(separator: ", "))")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }

                if parsed.ignoredBlanks > 0 && !text.isEmpty {
                    Text(parsed.ignoredBlanks == 1 ? "Ignored 1 blank entry" : "Ignored \(parsed.ignoredBlanks) blank entries")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }

                if let capacityMessage {
                    Text(capacityMessage)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.red)
                        .accessibilityLabel(capacityMessage)
                }

                Spacer()

                Button {
                    onAdd(parsed.validNames)
                    dismiss()
                } label: {
                    Text(addButtonTitle)
                        .font(.headline)
                        .frame(maxWidth: .infinity, minHeight: 52)
                }
                .buttonStyle(.borderedProminent)
                .disabled(!canAdd)
            }
            .padding(16)
            .navigationTitle("Paste List")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
            }
            .onAppear { editorFocused = true }
        }
    }

    private var addButtonTitle: String {
        let n = parsed.validNames.count
        return n == 1 ? "Add 1 Player" : "Add \(n) Players"
    }
}

struct FlowChips: View {
    let names: [String]

    var body: some View {
        FlexibleChipWrap(names: names)
    }
}

/// Simple wrapping chip layout without extra dependencies.
struct FlexibleChipWrap: View {
    let names: [String]

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            ForEach(rows, id: \.self) { row in
                HStack(spacing: 8) {
                    ForEach(row, id: \.self) { name in
                        Text(name)
                            .font(.subheadline.weight(.semibold))
                            .padding(.horizontal, 10)
                            .padding(.vertical, 6)
                            .background(Theme.courtGreen.opacity(0.16), in: Capsule())
                    }
                }
            }
        }
    }

    private var rows: [[String]] {
        var result: [[String]] = []
        var current: [String] = []
        var width = 0
        for name in names {
            let estimate = name.count + 4
            if width + estimate > 36, !current.isEmpty {
                result.append(current)
                current = [name]
                width = estimate
            } else {
                current.append(name)
                width += estimate
            }
        }
        if !current.isEmpty { result.append(current) }
        return result
    }
}
