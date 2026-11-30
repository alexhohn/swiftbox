import HomeboxKit
import SwiftUI

/// Sheet shown from the item editor to fill a new item from a product database.
/// A barcode coming from the scanner is searched at once; otherwise the code
/// can be typed or pasted, so the lookup is usable without a camera.
struct ProductSearchView: View {
    let barcode: String
    var onSelect: (BarcodeProduct) -> Void

    @Environment(SessionModel.self) private var session
    @State private var code: String
    @State private var products: [BarcodeProduct] = []
    @State private var isLoading = true
    @State private var errorMessage: String?
    @Environment(\.dismiss) private var dismiss

    init(barcode: String, onSelect: @escaping (BarcodeProduct) -> Void) {
        self.barcode = barcode
        self.onSelect = onSelect
        _code = State(initialValue: barcode)
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                if barcode.isEmpty {
                    HStack(spacing: 10) {
                        TextField("Barcode", text: $code)
                            .keyboardType(.numberPad)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                            .submitLabel(.search)
                            .onSubmit { Task { await search() } }
                        Button("Search") { Task { await search() } }
                            .buttonStyle(.borderedProminent)
                            .disabled(isLoading || code.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    }
                    .padding()
                }
                Group {
                    if isLoading {
                        ProgressView("Looking Up Product…")
                    } else if let errorMessage {
                        ContentUnavailableView {
                            Label("Lookup Failed", systemImage: "exclamationmark.triangle")
                        } description: {
                            Text(errorMessage)
                        } actions: {
                            Button("Retry") { Task { await search() } }
                        }
                    } else if products.isEmpty {
                        ContentUnavailableView {
                            Label("No Product Found", systemImage: "barcode")
                        } description: {
                            Text("No product database knows this barcode. You can still fill the item yourself.")
                        } actions: {
                            Button("Cancel") { dismiss() }
                        }
                    } else {
                        List(products, id: \.barcode) { product in
                            Button { onSelect(product); dismiss() } label: {
                                VStack(alignment: .leading, spacing: 4) {
                                    Text(product.item.name).font(.headline)
                                    if !product.item.description.isEmpty {
                                        Text(product.item.description).font(.caption).foregroundStyle(.secondary)
                                    }
                                    if let maker = product.manufacturer, !maker.isEmpty {
                                        Text(maker).font(.caption).foregroundStyle(.secondary)
                                    }
                                    if let engine = product.searchEngineName, !engine.isEmpty {
                                        Text(engine).font(.caption2).foregroundStyle(.tertiary)
                                    }
                                }
                            }
                        }
                    }
                }
            }
            .navigationTitle("Product Lookup")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel", systemImage: "xmark") { dismiss() }
                }
            }
            .task { if !barcode.isEmpty { await search() } }
        }
        .presentationDetents([.medium, .large])
    }

    private func search() async {
        let trimmed = code.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        isLoading = true
        errorMessage = nil
        var found: [BarcodeProduct] = []
        let message = await session.run { found = try await $0.productSearch(barcode: trimmed) }
        isLoading = false
        if let message {
            errorMessage = message
        } else {
            products = found
        }
    }
}
