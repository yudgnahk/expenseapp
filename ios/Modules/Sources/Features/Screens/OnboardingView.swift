import SwiftUI

struct OnboardingView: View {
    @Bindable var model: AppModel

    var body: some View {
        VStack(spacing: 24) {
            Spacer()
            Image(systemName: "text.bubble")
                .font(.system(size: 64))
                .foregroundStyle(.tint)
            Text(l: "onboarding.title")
                .font(.largeTitle.bold())
                .multilineTextAlignment(.center)
            Text(l: "onboarding.body")
                .multilineTextAlignment(.center)
                .foregroundStyle(.secondary)
            Spacer()
            Button {
                model.hasCompletedOnboarding = true
            } label: {
                Text(l: "onboarding.start").frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.large)
        }
        .padding()
        // TODO(week 6): pick primary currency, notification and Siri setup. Persist the flag in settings.
    }
}
