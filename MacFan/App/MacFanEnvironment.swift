import SwiftUI

extension View {
    /// What every MacFan window needs around its content.
    func macFanEnvironment(model: AppModel, settings: AppSettings) -> some View {
        modifier(MacFanEnvironment(model: model, settings: settings))
    }
}

private struct MacFanEnvironment: ViewModifier {
    let model: AppModel
    let settings: AppSettings

    func body(content: Content) -> some View {
        content
            // MacFan looks its copy up itself, so SwiftUI cannot know that a
            // new language changes it. A new identity rebuilds every sentence.
            // A new style changes every colour and font the same way.
            .id("\(settings.language.rawValue) \(settings.style.rawValue)")
            .preferredColorScheme(settings.style.isLight ? .light : .dark)
            .environment(model)
            .environment(model.thermal)
            .environment(model.control)
            .environment(model.coder)
            .environment(settings)
            .environment(\.locale, settings.locale)
    }
}
