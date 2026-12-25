//
//  SlideLookWindow.swift
//  TopPresenter
//
//  The look editor for one slide, in a window of its own.
//

import Combine
import SwiftData
import SwiftUI

struct SlideLookWindow: View {
    let slide: UUID
    @Environment(PresentationManager.self) private var pm
    @Environment(Cues.self) private var cues
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @State private var session: SlideLookSession?

    var body: some View {
        ZStack {
            Palette.stage
            if let session {
                LookEditor(slide: .init(title: session.slide.displayTitle, values: .init(cues.words(of: session.slide), .init(notes: session.slide.notes))))
                    .environment(session.pm)
                    .onChange(of: session.pm.lookRevision) { session.lookChanged() }
                    .onChange(of: session.slide.designData) {
                        session.slideChanged()
                        cues.wordsChanged(of: session.slide)
                    }
            }
        }
        .frame(minWidth: 1040, minHeight: 660)
        .onKeyWindowNotification(.increaseFontSize) { _ in session?.pm.stepMainTextSize(by: 2) }
        .onKeyWindowNotification(.decreaseFontSize) { _ in session?.pm.stepMainTextSize(by: -2) }
        .onKeyWindowNotification(.resetFontSize) { _ in session?.pm.stepMainTextSize(by: nil) }
        .onAppear {
            guard session == nil, let slide = context.model(PresentationSlide.self, id: slide) else { return }
            session = SlideLookSession(slide, look: pm.currentLook, screen: pm.displays.picture)
        }
        // Deleted meanwhile. An import says it from a thread of its own.
        .onReceive(NotificationCenter.default.publisher(for: .libraryDidChange).receive(on: DispatchQueue.main)) { _ in
            guard let slide = session?.slide, slide.modelContext == nil || slide.isDeleted else { return }
            session = nil
            dismiss()
        }
        .onDisappear { if let session { Task { await session.end() } } }
    }
}
