import SwiftUI

struct ModelBadge: View {
    @Environment(\.colorScheme) private var appearance
    let modelID: String
    var size: CGFloat = 26

    static func asset(for id: String) -> String? {
        let segments = id.lowercased().split(separator: "/")
        switch segments.first {
        case "openai": return "ModelOpenAI"
        case "anthropic": return "ModelClaude"
        case "google": return segments.dropFirst().first?.hasPrefix("gemini") == true ? "ModelGemini" : nil
        case "deepseek": return "ModelDeepSeek"
        case "qwen", "alibaba": return "ModelQwen"
        case "nvidia": return "ModelNVIDIA"
        case "meta", "meta-llama": return "ModelMeta"
        case "mistral", "mistralai": return "ModelMistral"
        case "x-ai", "xai": return "ModelXAI"
        default: return nil
        }
    }

    var body: some View {
        let palette = SoftUI(appearance: appearance)
        Group {
            if let asset = Self.asset(for: modelID) {
                Image(asset).resizable().scaledToFit()
            } else {
                Image(systemName: "cpu").resizable().scaledToFit()
            }
        }
        .foregroundStyle(palette.ink)
        .padding(size * 0.21)
        .frame(width: size, height: size)
        .background(palette.panel, in: RoundedRectangle(cornerRadius: size * 0.26))
        .accessibilityHidden(true)
    }
}
