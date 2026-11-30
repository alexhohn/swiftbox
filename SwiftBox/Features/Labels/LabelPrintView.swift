import HomeboxKit
import QuickLook
import SwiftUI

/// Renders a server-side label template for one item. The returned bytes are
/// shown in place for PNG and opened in QuickLook for both formats.
struct LabelPrintView: View {
    @Environment(SessionModel.self) private var session
    @Environment(\.dismiss) private var dismiss

    let item: Entity

    @State private var templates: [LabelTemplateSummary] = []
    @State private var selectedTemplateID: UUID?
    @State private var format: LabelRenderFormat = .png
    @State private var generatedData: Data?
    @State private var previewURL: URL?
    @State private var errorMessage: String?
    @State private var isLoading = true
    @State private var isGenerating = false

    private var selectedTemplate: LabelTemplateSummary? {
        templates.first { $0.id == selectedTemplateID }
    }

    private var previewImage: UIImage? {
        guard format == .png, let generatedData else { return nil }
        return UIImage(data: generatedData)
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("Template") {
                    if isLoading {
                        ProgressView()
                    } else if templates.isEmpty {
                        Text("No Label Templates")
                            .foregroundStyle(.secondary)
                    } else {
                        Picker("Template", selection: $selectedTemplateID) {
                            ForEach(templates) { template in
                                Text(template.name).tag(template.id as UUID?)
                            }
                        }
                        if let template = selectedTemplate {
                            LabeledContent("Size", value: "\(Int(template.width)) × \(Int(template.height)) mm")
                        }
                    }
                }

                Section("Output") {
                    Picker("Format", selection: $format) {
                        Text("PNG").tag(LabelRenderFormat.png)
                        Text("PDF").tag(LabelRenderFormat.pdf)
                    }
                    .pickerStyle(.segmented)

                    Button {
                        Task { await generate() }
                    } label: {
                        HStack {
                            Label("Generate Label", systemImage: "printer")
                            Spacer()
                            if isGenerating { ProgressView() }
                        }
                    }
                    .disabled(selectedTemplateID == nil || isGenerating)
                }

                if previewImage != nil || previewURL != nil {
                    Section("Preview") {
                        if let previewImage {
                            Image(uiImage: previewImage)
                                .resizable()
                                .scaledToFit()
                                .frame(maxWidth: .infinity, maxHeight: 220)
                        }
                        if let previewURL {
                            Button("Open", systemImage: "square.and.arrow.up") { open(previewURL) }
                        }
                    }
                }
            }
            .navigationTitle("Label")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
            .alert(
                "Error", isPresented: Binding(
                    get: { errorMessage != nil },
                    set: { if !$0 { errorMessage = nil } }
                ), presenting: errorMessage
            ) { _ in
                Button("OK", role: .cancel) {}
            } message: { Text($0) }
            .quickLookPreview($previewURL)
            .task { await load() }
        }
    }

    private func load() async {
        var result: [LabelTemplateSummary] = []
        let message = await session.run { api in result = try await api.labelTemplates() }
        isLoading = false
        if let message {
            errorMessage = message
            return
        }
        templates = result
        selectedTemplateID = result.first?.id
    }

    private func generate() async {
        guard let selectedTemplateID else { return }
        isGenerating = true
        defer { isGenerating = false }
        let request = LabelRenderRequest(itemIds: [item.id], format: format)
        var data: Data?
        let message = await session.run { api in
            data = try await api.renderLabelTemplate(id: selectedTemplateID, request)
        }
        if let message {
            errorMessage = message
            return
        }
        guard let data else { return }
        generatedData = data
        do {
            previewURL = try AttachmentFiles.write(
                data, attachmentID: UUID(),
                title: "label-\(item.id.uuidString.prefix(8)).\(format.rawValue)",
                mimeType: format == .pdf ? "application/pdf" : "image/png"
            )
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    /// QuickLook keeps the last preview URL after the sheet is dismissed.
    private func open(_ url: URL) {
        previewURL = nil
        Task { previewURL = url }
    }
}

#Preview {
    LabelPrintView(item: MockInventoryAPI.demo().items[0])
        .environment(SessionModel.demo())
}
