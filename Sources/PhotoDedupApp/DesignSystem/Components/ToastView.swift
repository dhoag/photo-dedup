import SwiftUI

// MARK: - ToastView

/// A bottom toast notification component.
///
/// Displays a temporary message with an optional undo action.
/// Uses capsule shape with ultraThinMaterial background for
/// a modern, floating appearance.
///
/// Example:
/// ```swift
/// ToastView(
///     message: "3 photos moved to trash",
///     undoAction: { restorePhotos() }
/// )
/// ```
struct ToastView: View {

    // MARK: - Properties

    /// The message to display.
    let message: String

    /// Optional undo action.
    let undoAction: (() -> Void)?

    // MARK: - Initialization

    init(
        message: String,
        undoAction: (() -> Void)? = nil
    ) {
        self.message = message
        self.undoAction = undoAction
    }

    // MARK: - Body

    var body: some View {
        HStack(spacing: DesignTokens.Spacing.md) {
            // Message
            Text(message)
                .font(DesignTokens.Typography.bodyMedium)
                .foregroundStyle(DesignTokens.Colors.textPrimary)

            // Undo button (if action provided)
            if let undoAction = undoAction {
                Button(action: undoAction) {
                    Text("Undo")
                        .font(DesignTokens.Typography.bodyMedium)
                        .foregroundStyle(DesignTokens.Colors.accent)
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, DesignTokens.Spacing.lg)
        .padding(.vertical, DesignTokens.Spacing.md)
        .background(.ultraThinMaterial)
        .clipShape(Capsule())
        .shadow(color: .black.opacity(0.25), radius: 16, y: 4)
    }
}

// MARK: - Toast Modifier

/// View modifier for presenting toast notifications.
struct ToastModifier: ViewModifier {

    // MARK: - Properties

    /// Binding to control toast visibility.
    @Binding var isPresented: Bool

    /// The message to display.
    let message: String

    /// Optional undo action.
    let undoAction: (() -> Void)?

    /// Duration before auto-dismiss (in seconds).
    let duration: Double

    // MARK: - State

    @State private var workItem: DispatchWorkItem?

    // MARK: - Body

    func body(content: Content) -> some View {
        ZStack {
            content

            VStack {
                Spacer()

                if isPresented {
                    ToastView(message: message, undoAction: undoAction)
                        .transition(.move(edge: .bottom).combined(with: .opacity))
                        .padding(.bottom, DesignTokens.Spacing.xl)
                        .onAppear {
                            scheduleAutoDismiss()
                        }
                        .onDisappear {
                            workItem?.cancel()
                        }
                }
            }
            .animation(.spring(response: 0.3, dampingFraction: 0.8), value: isPresented)
        }
    }

    // MARK: - Auto Dismiss

    private func scheduleAutoDismiss() {
        workItem?.cancel()

        let task = DispatchWorkItem {
            withAnimation {
                isPresented = false
            }
        }

        workItem = task
        DispatchQueue.main.asyncAfter(deadline: .now() + duration, execute: task)
    }
}

// MARK: - View Extension

extension View {
    /// Present a toast notification.
    ///
    /// - Parameters:
    ///   - isPresented: Binding to control visibility.
    ///   - message: The message to display.
    ///   - undoAction: Optional undo action.
    ///   - duration: Time before auto-dismiss (default 4 seconds).
    func toast(
        isPresented: Binding<Bool>,
        message: String,
        undoAction: (() -> Void)? = nil,
        duration: Double = 4.0
    ) -> some View {
        modifier(
            ToastModifier(
                isPresented: isPresented,
                message: message,
                undoAction: undoAction,
                duration: duration
            )
        )
    }
}

// MARK: - Toast Manager

/// Observable object for managing toast presentations.
@Observable
class ToastManager {

    // MARK: - Properties

    /// Whether a toast is currently showing.
    var isShowing: Bool = false

    /// Current toast message.
    var message: String = ""

    /// Current undo action.
    var undoAction: (() -> Void)?

    // MARK: - Methods

    /// Show a toast with the given message.
    ///
    /// - Parameters:
    ///   - message: The message to display.
    ///   - undoAction: Optional undo action.
    func show(message: String, undoAction: (() -> Void)? = nil) {
        self.message = message
        self.undoAction = undoAction

        withAnimation {
            isShowing = true
        }
    }

    /// Dismiss the current toast.
    func dismiss() {
        withAnimation {
            isShowing = false
        }
    }
}

// MARK: - Preview

#Preview("ToastView - Basic") {
    VStack {
        Spacer()

        ToastView(message: "3 photos moved to trash")

        Spacer()
            .frame(height: 40)
    }
    .frame(maxWidth: .infinity, maxHeight: .infinity)
    .background(DesignTokens.Colors.background)
}

#Preview("ToastView - With Undo") {
    VStack {
        Spacer()

        ToastView(
            message: "Deleted 5 duplicates",
            undoAction: { print("Undo tapped") }
        )

        Spacer()
            .frame(height: 40)
    }
    .frame(maxWidth: .infinity, maxHeight: .infinity)
    .background(DesignTokens.Colors.background)
}

#Preview("Toast Modifier") {
    struct PreviewWrapper: View {
        @State private var showToast = false

        var body: some View {
            VStack {
                Button("Show Toast") {
                    showToast = true
                }
                .buttonStyle(.borderedProminent)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(DesignTokens.Colors.background)
            .toast(
                isPresented: $showToast,
                message: "Action completed successfully",
                undoAction: { print("Undo!") }
            )
        }
    }

    return PreviewWrapper()
}
