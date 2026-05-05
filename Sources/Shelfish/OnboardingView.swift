import SwiftUI

/// Shown in place of the empty state on the very first launch (gated by
/// `@AppStorage("hasSeenOnboarding")`). Teaches the one non-obvious gesture:
/// drag from anywhere, hover the crab, the popover opens without clicking.
/// Auto-dismisses the moment the user adds their first item, OR when they
/// hit "Got it".
struct OnboardingView: View {
    let onDismiss: () -> Void

    @State private var arrowFloat: CGFloat = 0
    @State private var fileSlide: CGFloat = 0
    @State private var fileOpacity: CGFloat = 1

    var body: some View {
        VStack(spacing: 0) {
            Spacer(minLength: 0)
            gestureGraphic
                .frame(height: 120)
                .padding(.bottom, 18)

            Text("Welcome to Shelfish")
                .font(.system(size: 16, weight: .semibold, design: .rounded))

            Text("Here's the trick:")
                .font(.system(size: 12, design: .rounded))
                .foregroundStyle(.secondary)
                .padding(.top, 2)

            Text("Drag a file from anywhere — then **hover** the crab in the menu bar.")
                .font(.system(size: 13, design: .rounded))
                .multilineTextAlignment(.center)
                .padding(.horizontal, 24)
                .padding(.top, 14)

            Text("The shelf opens before you release. Drop directly in.")
                .font(.system(size: 12, design: .rounded))
                .foregroundStyle(.tertiary)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 24)
                .padding(.top, 6)

            Spacer(minLength: 0)

            Button(action: onDismiss) {
                Text("Got it")
                    .font(.system(size: 13, weight: .semibold, design: .rounded))
                    .frame(minWidth: 80)
            }
            .controlSize(.regular)
            .keyboardShortcut(.defaultAction)
            .padding(.bottom, 18)
        }
        .padding(.horizontal, 12)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .onAppear { startAnimations() }
    }

    /// A tiny diagram: a "file" tile slides up an animated arrow toward the
    /// menu bar (represented by the up-arrow tip), looping forever.
    private var gestureGraphic: some View {
        ZStack {
            // Vertical track with an arrowhead at the top.
            VStack(spacing: 0) {
                Image(systemName: "arrow.up")
                    .font(.system(size: 28, weight: .medium))
                    .foregroundStyle(.tint)
                Rectangle()
                    .fill(LinearGradient(
                        colors: [Color.accentColor.opacity(0.55), Color.accentColor.opacity(0)],
                        startPoint: .top, endPoint: .bottom
                    ))
                    .frame(width: 2)
                    .padding(.top, -4)
            }
            .offset(y: arrowFloat)

            // File "ghost" sliding up the track (loops).
            Image(systemName: "doc.fill")
                .font(.system(size: 22, weight: .medium))
                .foregroundStyle(.thickMaterial, .tint)
                .symbolRenderingMode(.palette)
                .shadow(color: .black.opacity(0.18), radius: 4, y: 2)
                .offset(y: fileSlide)
                .opacity(fileOpacity)
        }
    }

    private func startAnimations() {
        // Subtle bob on the arrow.
        withAnimation(.easeInOut(duration: 2.4).repeatForever(autoreverses: true)) {
            arrowFloat = -4
        }
        // File slides up + fades out near the arrow tip; restarts after a beat.
        animateFileLoop()
    }

    private func animateFileLoop() {
        fileSlide = 32
        fileOpacity = 1
        withAnimation(.easeInOut(duration: 1.6)) {
            fileSlide = -38
            fileOpacity = 0
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 2.0) {
            animateFileLoop()
        }
    }
}
